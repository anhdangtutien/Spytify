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
#[allow(dead_code)]
#[path = "../../src-tauri/src/ai/mod.rs"]
pub mod ai;

pub mod proxy {
    pub fn get_cors_proxy_url(url: &str) -> String {
        url.to_string()
    }
}

mod cloud_auth;
mod env_config;
mod google_oauth;
mod livekit_auth;
mod media_bridge;
mod media_cache;
mod offline_dl;
mod player_state;
mod playlist_import;
mod spyjam_rt;
mod styles;
mod totp;
mod tour;
mod ui_icons;
mod updater;
mod voice_bridge;

use ai::MusicAiEngine;
use audio::AudioPlayerManager;
use base64::Engine as _;
use cloud_auth::{
    cloud_delete_album, cloud_login, cloud_login_or_create_google_user, cloud_register,
    cloud_sync_pull, cloud_sync_push, merge_cloud_albums_respecting_tombstones,
    validate_auth_inputs,
};
use google_oauth::run_google_oauth_login;
use db::DatabaseManager;
use dioxus::desktop::tao::window::Icon;
use dioxus::desktop::wry::http::Response as HttpResponse;
use dioxus::desktop::{
    trayicon, use_global_shortcut, use_tray_icon_event_handler, use_tray_menu_event_handler,
    use_window, Config, LogicalSize, WindowBuilder,
};
use dioxus::prelude::*;
use env_config::FerrumCloudConfig;
use livekit_auth::create_livekit_token;
use media_bridge::{
    build_eq_curve_svg_paths, default_featured_tracks, fetch_lyrics_native,
    interleave_search_tracks, scan_local_audio_dir, LyricLine, DJ_RADIO_BOTS, EQ_BAND_LABELS,
    EQ_PRESETS, GENRE_CATEGORIES, PLAYER_JS, POPULAR_SEARCHES, SPY_PRESET_AVATARS,
    THEMED_COLLECTIONS, THEME_PALETTE,
};
use media_cache::{decode_data_url_image, format_bytes, DiskMediaCache, MediaKind};
use models::{RecommendationResult, Track, TrackSource, User as LocalUser};
use offline_dl::{download_track_offline, open_folder_in_explorer, pick_folder_native};
use player_state::{
    compute_crossfade_in_gain, compute_crossfade_out_gain, compute_effective_crossfade_secs,
    filter_and_sort_tracks, format_duration, reorder_vec, search_result_to_track,
    should_crossfade_repeat_one, source_badge_label, AppView, NavHistory, QueueNavigator,
    RepeatMode, SearchSourceFilter, TrackSortMode, WindowMode,
};
use playlist_import::{
    detect_external_playlist_provider, import_external_playlist, pick_best_youtube_match,
};
use tour::{compute_tour_card_position, tour_steps, TourSpotlightRect};
use totp::{build_otpauth_uri, build_qr_image_url, generate_totp_secret, verify_totp_code};
use updater::{check_github_update, open_external_url, UpdateInfo, CURRENT_FERRUM_VERSION};
use serde::{Deserialize, Serialize};
use spyjam_rt::{
    build_official_welcome_message, create_cloud_server, dm_room_id,
    ensure_official_server_in_list, extract_server_invite_from_dm, extract_watch_party_video_id,
    fetch_channel_messages,
    fetch_cloud_follow_graph, fetch_cloud_profiles, fetch_cloud_server_invites,
    fetch_cloud_servers, fetch_dm_messages, filter_slash_commands, now_millis,
    post_channel_message, post_dm_message, prune_stale_peers, prune_stale_voice_peers,
    push_cloud_follow, push_cloud_server_invite, remove_cloud_follow, remove_cloud_server_invite,
    update_cloud_server, CallInvite, CloudFollowEdge, CloudServerInvite, ListeningInfo, OnlinePeer,
    RemoteCommand, RtEvent, SpyJamChannel, SpyJamDmMessage, SpyJamMessage, SpyJamProfile,
    SpyJamRtHandle, SpyJamServer, VoicePeer, WatchPartyState, BOT_SLASH_COMMANDS,
    OFFICIAL_COMMUNITY_SERVER_ID, OFFICIAL_COMMUNITY_WELCOME_CHANNEL_ID,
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
const SPY_JAM_ICON_PNG: &[u8] = include_bytes!("../../src/assets/spy-jam-icon.png");
const SPY_JAM_BRAND_PNG: &[u8] = include_bytes!("../../src/assets/spy-jam-brand-logo.png");

#[derive(Debug, Clone, Serialize, Deserialize)]
struct FerrumAlbum {
    id: String,
    title: String,
    tracks: Vec<Track>,
    #[serde(default)]
    cover_art: Option<String>,
    #[serde(default)]
    description: Option<String>,
}

fn get_album_cover_layers(alb: &FerrumAlbum) -> (Option<String>, Option<String>, Option<String>) {
    let mut unique: Vec<String> = Vec::new();
    if let Some(ref c) = alb.cover_art {
        let t = c.trim();
        if !t.is_empty() {
            unique.push(t.to_string());
        }
    }
    for tr in &alb.tracks {
        if let Some(ref c) = tr.cover_art {
            let t = c.trim();
            if !t.is_empty() && !unique.iter().any(|x| x == t) {
                unique.push(t.to_string());
                if unique.len() >= 3 {
                    break;
                }
            }
        }
    }
    let primary = unique.first().cloned();
    let layer2 = unique.get(1).cloned().or_else(|| primary.clone());
    let layer3 = unique.get(2).cloned().or_else(|| layer2.clone());
    (primary, layer2, layer3)
}

async fn measure_tour_step_rect(step_idx: usize) -> Option<TourSpotlightRect> {
    let steps = tour_steps();
    let step = steps.get(step_idx)?;
    let sel = step.target?;
    let fb = step.fallback_target.unwrap_or("");
    let max_h = step.max_spotlight_height.unwrap_or(0.0);
    let sel_json = serde_json::to_string(sel).ok()?;
    let fb_json = serde_json::to_string(fb).ok()?;
    let script = format!(
        "return window.__spytifyPlayer && window.__spytifyPlayer.measureTourTarget ? window.__spytifyPlayer.measureTourTarget({sel_json}, {fb_json}, {max_h}) : null;"
    );
    let val = document::eval(&script).join::<serde_json::Value>().await.ok()?;
    if val.is_null() {
        None
    } else {
        serde_json::from_value::<TourSpotlightRect>(val).ok()
    }
}

fn persist_albums(db_opt: &Option<Arc<DatabaseManager>>, user_id: &str, albs: &[FerrumAlbum]) {
    if let Some(ref db) = db_opt {
        if let Ok(json) = serde_json::to_string(albs) {
            let _ = db.kv_set("ferrum_albums", user_id, &json);
        }
    }
}

fn load_deleted_album_ids(db_opt: &Option<Arc<DatabaseManager>>, user_id: &str) -> HashSet<String> {
    let Some(ref db) = db_opt else {
        return HashSet::new();
    };
    db.kv_get("ferrum_deleted_albums", user_id)
        .ok()
        .flatten()
        .and_then(|raw| serde_json::from_str::<Vec<String>>(&raw).ok())
        .unwrap_or_default()
        .into_iter()
        .collect()
}

fn record_deleted_album_id(db_opt: &Option<Arc<DatabaseManager>>, user_id: &str, album_id: &str) {
    let clean = album_id.trim();
    if clean.is_empty() {
        return;
    }
    let Some(ref db) = db_opt else {
        return;
    };
    let mut ids: Vec<String> = db
        .kv_get("ferrum_deleted_albums", user_id)
        .ok()
        .flatten()
        .and_then(|raw| serde_json::from_str::<Vec<String>>(&raw).ok())
        .unwrap_or_default();
    ids.retain(|x| x != clean);
    ids.push(clean.to_string());
    if ids.len() > 500 {
        let drop_n = ids.len() - 500;
        ids.drain(0..drop_n);
    }
    if let Ok(raw) = serde_json::to_string(&ids) {
        let _ = db.kv_set("ferrum_deleted_albums", user_id, &raw);
    }
}

fn is_official_server_opted_out(db_opt: &Option<Arc<DatabaseManager>>, user_id: &str) -> bool {
    let Some(ref db) = db_opt else {
        return false;
    };
    db.kv_get("ferrum_official_optout", user_id)
        .ok()
        .flatten()
        .map(|v| v == "1")
        .unwrap_or(false)
}

fn save_dm_local(db_opt: &Option<Arc<DatabaseManager>>, dm: &SpyJamDmMessage) {
    if let Some(ref db) = db_opt {
        if let Ok(j) = serde_json::to_string(dm) {
            let _ = db.save_dm_message(&dm.id, &dm.room_id, now_millis() as i64, &j, 500);
        }
    }
}

fn load_dm_local(db_opt: &Option<Arc<DatabaseManager>>, room_id: &str) -> Vec<SpyJamDmMessage> {
    let Some(ref db) = db_opt else {
        return Vec::new();
    };
    db.get_dm_messages(room_id, 60)
        .unwrap_or_default()
        .into_iter()
        .filter_map(|s| serde_json::from_str::<SpyJamDmMessage>(&s).ok())
        .collect()
}

fn join_livekit_voice_js(ws_url: &str, token: &str, room: &str, mic_enabled: bool) {
    let ws_j = serde_json::to_string(ws_url).unwrap_or_else(|_| "\"\"".to_string());
    let tok_j = serde_json::to_string(token).unwrap_or_else(|_| "\"\"".to_string());
    let rm_j = serde_json::to_string(room).unwrap_or_else(|_| "\"\"".to_string());
    let mic_b = if mic_enabled { "true" } else { "false" };
    let js = format!(
        "window.__spytifyVoice && window.__spytifyVoice.join({ws_j}, {tok_j}, {rm_j}, {mic_b});"
    );
    let _ = document::eval(&js);
}

fn render_voice_tile_inner(
    name: &str,
    avatar: Option<&str>,
    is_self: bool,
    is_muted: bool,
    is_speaking: bool,
    is_sharing: bool,
    vi: bool,
) -> Element {
    let initial = name
        .trim()
        .chars()
        .next()
        .unwrap_or('S')
        .to_uppercase()
        .to_string();
    let av_opt = avatar.filter(|s| !s.trim().is_empty());
    rsx! {
        div {
            class: "voice-tile-avatar-wrap",
            div {
                class: "voice-tile-avatar",
                if let Some(av) = av_opt {
                    img { src: "{av}" }
                } else {
                    span { "{initial}" }
                }
            }
            if is_muted {
                span {
                    class: "voice-tile-muted-badge",
                    SvgIcon { path_html: ICON_MIC_OFF, size: 13 }
                }
            }
        }
        div {
            class: "voice-tile-tag",
            span { class: "voice-tile-name", "{name}" }
            if is_self {
                span { class: "voice-tile-you", {if vi { "(Bạn)" } else { "(You)" }} }
            }
            if is_sharing {
                span {
                    class: "voice-badge-share",
                    SvgIcon { path_html: ICON_MONITOR, size: 10 }
                    span { "SHARE" }
                }
            }
            if is_speaking {
                span { class: "voice-speaking-dot" }
            }
        }
    }
}

fn parse_track_from_peer_value(val: &serde_json::Value) -> Option<Track> {
    if let Ok(tr) = serde_json::from_value::<Track>(val.clone()) {
        if !tr.path_or_url.trim().is_empty() {
            return Some(tr);
        }
    }
    let path_or_url = val.get("path_or_url").and_then(|v| v.as_str())?.to_string();
    if path_or_url.trim().is_empty() {
        return None;
    }
    let src_raw = val
        .get("source")
        .and_then(|v| v.as_str())
        .unwrap_or("youtube")
        .to_lowercase();
    let source = match src_raw.as_str() {
        "audius" => TrackSource::Audius,
        "soundcloud" => TrackSource::SoundCloud,
        "local" => TrackSource::Local,
        _ => TrackSource::YouTube,
    };
    Some(Track {
        id: val
            .get("id")
            .and_then(|v| v.as_str())
            .unwrap_or(&path_or_url)
            .to_string(),
        title: val
            .get("title")
            .and_then(|v| v.as_str())
            .unwrap_or("Track")
            .to_string(),
        artist: val
            .get("artist")
            .and_then(|v| v.as_str())
            .unwrap_or("Unknown")
            .to_string(),
        album: val
            .get("album")
            .and_then(|v| v.as_str())
            .unwrap_or("Nghe cùng")
            .to_string(),
        duration_secs: val
            .get("duration_secs")
            .and_then(|v| v.as_u64())
            .unwrap_or(0),
        path_or_url,
        cover_art: val
            .get("cover_art")
            .and_then(|v| v.as_str())
            .map(|s| s.to_string()),
        source,
        file_size_bytes: None,
    })
}

fn compute_live_seek_secs(progress_opt: Option<f64>, updated_ms_opt: Option<u64>) -> f64 {
    let base = progress_opt.unwrap_or(0.0).max(0.0);
    if let Some(updated) = updated_ms_opt {
        let now = now_millis();
        if now > updated {
            let delta = ((now - updated) as f64) / 1000.0;
            if delta < 600.0 {
                return base + delta;
            }
        }
    }
    base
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
    initial_email: Option<String>,
    has_avatar: bool,
    initial_close_to_tray: bool,
    initial_remote_enabled: bool,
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
    initial_tour_seen: bool,
    initial_tour_auto_show: bool,
}

fn load_window_icon() -> Option<Icon> {
    let img = image::load_from_memory(BRAND_LOGO_PNG).ok()?.into_rgba8();
    let (w, h) = img.dimensions();
    Icon::from_rgba(img.into_raw(), w, h).ok()
}

fn load_tray_icon() -> Option<trayicon::DioxusTrayIcon> {
    let img = image::load_from_memory(BRAND_LOGO_PNG).ok()?.into_rgba8();
    let (w, h) = img.dimensions();
    trayicon::DioxusTrayIcon::from_rgba(img.into_raw(), w, h).ok()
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
        initial_email,
        raw_avatar,
        close_to_tray,
        remote_enabled,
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
        initial_tour_seen,
        initial_tour_auto_show,
    ) = if let Some(ref db_arc) = db {
        let saved_active_id = db_arc
            .kv_get("ferrum_auth", "active_user_id")
            .ok()
            .flatten();
        let users = db_arc.get_all_local_users().unwrap_or_default();
        let picked_user = match saved_active_id.as_deref() {
            Some("guest") => None,
            Some(saved_id) => users
                .iter()
                .find(|u| u.id == saved_id)
                .or_else(|| users.first()),
            None => users.first(),
        };
        let (uid, uname, mut dname, lbl, uemail, av) = picked_user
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
                    u.email.clone(),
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
                    None,
                )
            });
        let close_tray = db_arc
            .kv_get("ferrum_prefs", "close_to_tray")
            .ok()
            .flatten()
            .map(|v| v != "false")
            .unwrap_or(true);
        let remote_on = db_arc
            .kv_get("ferrum_prefs", "remote_host_enabled")
            .ok()
            .flatten()
            .map(|v| v == "true")
            .unwrap_or(false);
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

        let tour_seen = db_arc
            .kv_get("ferrum_prefs", "onboarding_seen_version")
            .ok()
            .flatten()
            .as_deref()
            == Some(CURRENT_FERRUM_VERSION);
        let tour_auto_show = db_arc
            .kv_get("ferrum_prefs", "onboarding_auto_show")
            .ok()
            .flatten()
            .as_deref()
            != Some("false");

        (
            uid,
            uname,
            dname,
            lbl,
            uemail,
            av,
            close_tray,
            remote_on,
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
            tour_seen,
            tour_auto_show,
        )
    } else {
        (
            "guest".to_string(),
            "guest".to_string(),
            "Spytify Listener".to_string(),
            "@guest".to_string(),
            None,
            None,
            true,
            false,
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
            false,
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
        initial_email,
        has_avatar: avatar_bytes.is_some(),
        initial_close_to_tray: close_to_tray,
        initial_remote_enabled: remote_enabled,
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
        initial_tour_seen,
        initial_tour_auto_show,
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

fn build_smartdj_recommendations(
    mode: &str,
    seed: u64,
    user_id: &str,
    db: Option<&Arc<DatabaseManager>>,
    queue_tracks: &[Track],
    trending: &[Track],
    favorites: &[Track],
    local_tracks: &[Track],
    history: &[Track],
) -> Vec<RecommendationResult> {
    if mode == "off" {
        return Vec::new();
    }
    let queued_ids: HashSet<&str> = queue_tracks.iter().map(|t| t.id.as_str()).collect();
    let mut seen: HashSet<String> = HashSet::new();
    let mut cands: Vec<Track> = Vec::new();
    let source_iter: Box<dyn Iterator<Item = &Track>> = if mode == "mix" {
        Box::new(
            favorites
                .iter()
                .chain(history.iter())
                .chain(trending.iter())
                .chain(local_tracks.iter()),
        )
    } else {
        Box::new(
            trending
                .iter()
                .chain(favorites.iter())
                .chain(local_tracks.iter())
                .chain(history.iter()),
        )
    };
    for tr in source_iter {
        if mode == "fresh" && queued_ids.contains(tr.id.as_str()) {
            continue;
        }
        if seen.insert(tr.id.clone()) {
            cands.push(tr.clone());
        }
    }
    if cands.is_empty() {
        for tr in trending.iter().chain(favorites.iter()).chain(local_tracks.iter()) {
            if seen.insert(tr.id.clone()) {
                cands.push(tr.clone());
            }
        }
    }
    if cands.is_empty() {
        return Vec::new();
    }

    let mut recs = if let Some(db_arc) = db {
        MusicAiEngine::recommend(user_id, &cands, db_arc)
    } else {
        cands
            .into_iter()
            .enumerate()
            .map(|(i, track)| RecommendationResult {
                track,
                match_score: (94.0 - (i as f32) * 2.5).max(60.0),
                reason: if mode == "mix" {
                    "Smart DJ Mix".to_string()
                } else {
                    "Fresh Discovery".to_string()
                },
            })
            .collect()
    };

    if recs.len() > 1 && seed > 0 {
        let shift = ((seed as usize) * 3) % recs.len();
        recs.rotate_left(shift);
    }
    recs.truncate(8);
    recs
}

fn apply_eq_to_webview(enabled: bool, gains: [f32; 10]) {
    let en_js = if enabled { "true" } else { "false" };
    let js = format!(
        "window.__spytifyPlayer && (window.__spytifyPlayer.setEqEnabled({en_js}), window.__spytifyPlayer.setEqGains([{:.1},{:.1},{:.1},{:.1},{:.1},{:.1},{:.1},{:.1},{:.1},{:.1}]));",
        gains[0], gains[1], gains[2], gains[3], gains[4], gains[5], gains[6], gains[7], gains[8], gains[9]
    );
    let _ = document::eval(&js);
}

fn main() {
    let (services, avatar_bytes) = init_services();
    let avatar_arc = Arc::new(avatar_bytes);

    let head = format!(
        "<meta charset=\"utf-8\"><title>Spytify</title><link rel=\"preconnect\" href=\"https://fonts.googleapis.com\"><link rel=\"preconnect\" href=\"https://fonts.gstatic.com\" crossorigin><link href=\"https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:wght@400;500;600;700;800&family=Be+Vietnam+Pro:wght@300;400;500;600;700;800&family=Inter:wght@400;500;600;700&display=swap\" rel=\"stylesheet\"><style>{}</style><script>{}</script><script>{}</script>",
        styles::APP_CSS,
        PLAYER_JS,
        voice_bridge::VOICE_JS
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
                    .header("Access-Control-Allow-Origin", "*")
                    .body(Cow::Borrowed(BRAND_LOGO_PNG))
                    .unwrap();
            }
            if path == "/spyjam-icon" {
                return HttpResponse::builder()
                    .header("Content-Type", "image/png")
                    .header("Access-Control-Allow-Origin", "*")
                    .body(Cow::Borrowed(SPY_JAM_ICON_PNG))
                    .unwrap();
            }
            if path == "/spyjam-brand" {
                return HttpResponse::builder()
                    .header("Content-Type", "image/png")
                    .header("Access-Control-Allow-Origin", "*")
                    .body(Cow::Borrowed(SPY_JAM_BRAND_PNG))
                    .unwrap();
            }
            if path == "/avatar" {
                if let Some(ref bytes) = *avatar_arc {
                    return HttpResponse::builder()
                        .header("Content-Type", "image/jpeg")
                        .header("Access-Control-Allow-Origin", "*")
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
    let mut sidebar_collapsed = use_signal(|| true);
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
    let mut lyric_offset = use_signal(|| 0.0f64);
    let mut show_whats_new = use_signal(|| false);
    let mut show_create_album_modal = use_signal(|| false);
    let mut show_curate_album_modal = use_signal(|| false);
    let mut curate_album_title = use_signal(String::new);
    let mut curate_album_desc = use_signal(String::new);
    let mut curate_album_search = use_signal(String::new);
    let mut curate_selected_ids = use_signal(HashSet::<String>::new);
    let mut crossfade_in_active = use_signal(|| false);
    let mut crossfade_triggered_track = use_signal(String::new);
    let mut is_player_minimized = use_signal(|| false);
    let mut user_minimized_player = use_signal(|| false);
    let mut queue_source_filter = use_signal(|| (true, true, true));
    let mut downloading_track_id = use_signal(|| Option::<String>::None);
    let mut downloaded_track_ids = use_signal(HashSet::<String>::new);
    let mut smartdj_picks = use_signal(Vec::<RecommendationResult>::new);
    let mut smartdj_mode = use_signal(|| "fresh".to_string());
    let mut smartdj_seed = use_signal(|| 0u64);
    let mut update_checking = use_signal(|| false);
    let mut update_status_msg = use_signal(String::new);
    let mut update_modal_info = use_signal(|| Option::<UpdateInfo>::None);
    let mut show_update_modal = use_signal(|| false);
    let mut show_import_album_modal = use_signal(|| false);
    let mut import_album_url = use_signal(String::new);
    let mut import_album_custom_title = use_signal(String::new);
    let mut import_album_busy = use_signal(|| false);
    let mut import_album_status = use_signal(String::new);
    let mut import_album_progress = use_signal(|| (0usize, 0usize, 0usize));
    let mut import_album_error = use_signal(String::new);
    let import_cancel_flag = use_signal(|| Arc::new(std::sync::atomic::AtomicBool::new(false)));
    let mut tour_auto_show = use_signal(|| svc.initial_tour_auto_show);
    let mut show_tour = use_signal(|| svc.initial_tour_auto_show && !svc.initial_tour_seen);
    let mut tour_step_idx = use_signal(|| 0usize);
    let mut tour_rect = use_signal(|| Option::<TourSpotlightRect>::None);
    let mut tour_opened_queue = use_signal(|| false);
    let mut artist_mix_modal = use_signal(|| Option::<(String, String)>::None);
    let mut artist_mix_tracks = use_signal(Vec::<Track>::new);
    let mut is_loading_artist_mix = use_signal(|| false);
    let mut eq_enabled = use_signal(|| true);
    let mut eq_preset = use_signal(|| "flat".to_string());
    let mut eq_gains = use_signal(|| [0.0f32; 10]);
    let mut eq_fx_preset = use_signal(|| "normal".to_string());
    let mut eq_custom_presets = use_signal(|| {
        svc.db
            .as_ref()
            .and_then(|d| d.kv_get("ferrum_prefs", "ferrum_eq_custom_presets").ok().flatten())
            .and_then(|j| serde_json::from_str::<Vec<(String, [f32; 10])>>(&j).ok())
            .unwrap_or_default()
    });
    let mut eq_saving_custom = use_signal(|| false);
    let mut eq_new_preset_name = use_signal(String::new);
    let mut playback_rate = use_signal(|| 1.0f32);
    let mut settings_tab = use_signal(|| "account".to_string());
    let mut settings_search = use_signal(String::new);
    let mut settings_editing_bio = use_signal(|| false);
    let mut crossfade_secs = use_signal(|| {
        svc.db
            .as_ref()
            .and_then(|d| d.kv_get("ferrum_prefs", "ferrum_crossfade").ok().flatten())
            .and_then(|v| v.parse::<u8>().ok())
            .unwrap_or(5u8)
    });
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
    let mut spyjam_servers = use_signal(Vec::<SpyJamServer>::new);
    let mut selected_server_id = use_signal(|| Option::<String>::None);
    let mut selected_channel_id = use_signal(|| Option::<String>::None);
    let mut spyjam_messages = use_signal(Vec::<SpyJamMessage>::new);
    let mut spyjam_draft = use_signal(String::new);
    let mut new_server_name = use_signal(String::new);
    let mut show_create_server_modal = use_signal(|| false);
    let mut spyjam_notice = use_signal(String::new);
    let mut spyjam_friends_mode = use_signal(|| true);
    let mut spyjam_friends_tab = use_signal(|| "online".to_string());
    let mut spyjam_friend_search = use_signal(String::new);
    let mut spyjam_profiles = use_signal(Vec::<SpyJamProfile>::new);
    let mut active_dm_user = use_signal(|| Option::<SpyJamProfile>::None);
    let mut dm_messages = use_signal(Vec::<SpyJamDmMessage>::new);
    let mut dm_draft = use_signal(String::new);
    let mut following_ids = use_signal(HashSet::<String>::new);
    let mut incoming_followers = use_signal(Vec::<CloudFollowEdge>::new);
    let mut add_friend_input = use_signal(String::new);
    let mut add_friend_feedback = use_signal(|| Option::<(bool, String)>::None);
    let mut incoming_server_invites = use_signal(Vec::<CloudServerInvite>::new);
    let mut unread_dm_senders = use_signal(HashSet::<String>::new);
    let mut show_invite_server_modal = use_signal(|| false);
    let mut show_create_channel_modal = use_signal(|| false);
    let mut new_channel_name = use_signal(String::new);
    let mut new_channel_kind = use_signal(|| "text".to_string());
    let mut online_peers = use_signal(HashMap::<String, OnlinePeer>::new);
    let mut voice_peers = use_signal(HashMap::<String, VoicePeer>::new);
    let mut active_voice = use_signal(|| Option::<(String, String, String)>::None);
    let mut voice_muted = use_signal(|| false);
    let mut voice_deafened = use_signal(|| false);
    let mut voice_lk_connected = use_signal(|| false);
    let mut voice_lk_connecting = use_signal(|| false);
    let mut voice_speaking_ids = use_signal(Vec::<String>::new);
    let mut voice_lk_participants = use_signal(Vec::<(String, String)>::new);
    let mut dm_call_connected = use_signal(|| false);
    let mut incoming_call = use_signal(|| Option::<CallInvite>::None);
    let mut outgoing_call_target = use_signal(|| Option::<(String, String)>::None);
    let mut listening_along_peer_id = use_signal(|| Option::<String>::None);
    let mut active_watch_party = use_signal(|| Option::<WatchPartyState>::None);
    let mut pending_chat_image = use_signal(|| Option::<String>::None);
    let mut pending_dm_image = use_signal(|| Option::<String>::None);
    let mut lightbox_image_url = use_signal(|| Option::<String>::None);
    let mut wp_expanded = use_signal(|| true);
    let mut wp_search_input = use_signal(String::new);
    let mut wp_search_results = use_signal(Vec::<Track>::new);
    let mut wp_searching = use_signal(|| false);
    let mut wp_queue = use_signal(Vec::<(String, String, String)>::new);
    let mut wp_panel_open = use_signal(|| true);
    let mut voice_screen_sharing = use_signal(|| false);
    let mut voice_screen_fps = use_signal(|| 60u32);
    let mut voice_remote_screen = use_signal(String::new);
    let mut active_dj_bot = use_signal(|| Option::<String>::None);
    let mut voice_controls_collapsed = use_signal(|| false);
    let mut show_spyjam_members = use_signal(|| true);
    let mut drag_album_from = use_signal(|| Option::<usize>::None);
    let mut drag_album_over = use_signal(|| Option::<usize>::None);
    let mut drag_queue_from = use_signal(|| Option::<usize>::None);
    let mut drag_queue_over = use_signal(|| Option::<usize>::None);

    // Chặng 6 & 9: Auth, 2FA TOTP, Cloud Sync, System Tray, Media Keys & Spytify Remote
    let mut active_user_id = use_signal(|| svc.user_id.clone());
    let mut active_username = use_signal(|| svc.username.clone());
    let mut active_user_label = use_signal(|| svc.user_label.clone());
    let mut active_email = use_signal(|| svc.initial_email.clone());
    let mut is_guest_session = use_signal(|| svc.user_id == "guest");

    let mut close_to_tray = use_signal(|| svc.initial_close_to_tray);
    let mut remote_host_enabled = use_signal(|| svc.initial_remote_enabled);
    let mut remote_last_cmd = use_signal(|| String::new());
    let mut show_remote_modal = use_signal(|| false);

    let mut show_auth_modal = use_signal(|| false);
    let mut auth_tab = use_signal(|| "login".to_string());
    let mut auth_identifier = use_signal(String::new);
    let mut auth_email_input = use_signal(String::new);
    let mut auth_display_input = use_signal(String::new);
    let mut auth_password = use_signal(String::new);
    let mut auth_busy = use_signal(|| false);
    let mut google_auth_busy = use_signal(|| false);
    let mut auth_error = use_signal(String::new);
    let mut auth_success = use_signal(String::new);
    let mut totp_enabled = use_signal(|| {
        svc.db
            .as_ref()
            .and_then(|d| d.kv_get("ferrum_totp", &svc.user_id).ok().flatten())
            .filter(|s| !s.trim().is_empty())
            .is_some()
    });
    let mut totp_setup_secret = use_signal(|| Option::<String>::None);
    let mut totp_code_input = use_signal(String::new);
    let mut totp_feedback = use_signal(String::new);
    let mut pending_totp_user = use_signal(|| Option::<LocalUser>::None);
    let mut pending_totp_code = use_signal(String::new);

    let mut cloud_sync_busy = use_signal(|| false);
    let mut cloud_sync_msg = use_signal(String::new);
    let mut pending_sys_action = use_signal(|| Option::<&'static str>::None);

    // System Tray Icon & Menu (dioxus::desktop::trayicon)
    use_hook(|| {
        use trayicon::menu::{Menu, MenuItem, PredefinedMenuItem};
        let menu = Menu::new();
        let show_item = MenuItem::with_id("tray_show", "Mở Spytify", true, None);
        let mini_item = MenuItem::with_id("tray_mini", "Mini Player", true, None);
        let play_item = MenuItem::with_id("tray_play", "Phát / Tạm dừng", true, None);
        let prev_item = MenuItem::with_id("tray_prev", "Bài trước", true, None);
        let next_item = MenuItem::with_id("tray_next", "Bài tiếp", true, None);
        let quit_item = MenuItem::with_id("tray_quit", "Thoát Spytify", true, None);
        let sep1 = PredefinedMenuItem::separator();
        let sep2 = PredefinedMenuItem::separator();
        let _ = menu.append_items(&[
            &show_item, &mini_item, &sep1, &play_item, &prev_item, &next_item, &sep2, &quit_item,
        ]);
        trayicon::init_tray_icon(menu, load_tray_icon())
    });

    use_tray_icon_event_handler(move |ev| {
        if let trayicon::TrayIconEvent::Click {
            button: trayicon::MouseButton::Left,
            button_state: trayicon::MouseButtonState::Up,
            ..
        } = ev
        {
            pending_sys_action.set(Some("show"));
        }
    });

    use_tray_menu_event_handler(move |ev| match ev.id.as_ref() {
        "tray_show" => pending_sys_action.set(Some("show")),
        "tray_mini" => pending_sys_action.set(Some("mini")),
        "tray_play" => pending_sys_action.set(Some("toggle")),
        "tray_prev" => pending_sys_action.set(Some("prev")),
        "tray_next" => pending_sys_action.set(Some("next")),
        "tray_quit" => pending_sys_action.set(Some("quit")),
        _ => {}
    });

    // Global Hardware Media Keys (Play/Pause, Next, Prev)
    let _ = use_global_shortcut("MediaPlayPause", move || {
        pending_sys_action.set(Some("toggle"));
    });
    let _ = use_global_shortcut("MediaTrackNext", move || {
        pending_sys_action.set(Some("next"));
    });
    let _ = use_global_shortcut("MediaTrackPrevious", move || {
        pending_sys_action.set(Some("prev"));
    });

    // Startup fetches: Top Hits (YouTube) + Cloud Servers
    let svc_boot = svc.clone();
    use_effect(move || {
        let svc_t = svc_boot.clone();
        spawn(async move {
            if let Ok(items) = sources::youtube::search_youtube("Top Hits 2025 official music").await
            {
                let tracks: Vec<Track> =
                    items.into_iter().take(20).map(search_result_to_track).collect();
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
                if let Ok(profiles) = fetch_cloud_profiles(svc_t.cloud_cfg.clone()).await {
                    spyjam_profiles.set(profiles);
                }
                if let Ok((f_ids, f_edges)) =
                    fetch_cloud_follow_graph(svc_t.cloud_cfg.clone(), svc_t.user_id.clone()).await
                {
                    let mut set = HashSet::new();
                    for id in f_ids {
                        set.insert(id);
                    }
                    following_ids.set(set);
                    incoming_followers.set(f_edges);
                }
                if let Ok(invs) =
                    fetch_cloud_server_invites(svc_t.cloud_cfg.clone(), svc_t.user_id.clone()).await
                {
                    incoming_server_invites.set(invs);
                }
                if svc_t.initial_remote_enabled && svc_t.user_id != "guest" {
                    if let Some(ref rt) = svc_t.rt_handle {
                        rt.set_remote_host(true, "Spytify Ferrum Desktop".to_string());
                    }
                }
                let mut servers = fetch_cloud_servers(svc_t.cloud_cfg.clone()).await.unwrap_or_default();
                let opted_out = is_official_server_opted_out(&svc_t.db, &svc_t.user_id);
                ensure_official_server_in_list(&mut servers, &svc_t.user_id, &svc_t.username, opted_out);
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
                    let mut loaded = fetch_channel_messages(
                        svc_t.cloud_cfg.clone(),
                        sid.clone(),
                        cid.clone(),
                        50,
                    )
                    .await
                    .map(|(_, _, msgs)| msgs)
                    .unwrap_or_default();
                    if sid == OFFICIAL_COMMUNITY_SERVER_ID
                        && cid == OFFICIAL_COMMUNITY_WELCOME_CHANNEL_ID
                        && loaded.is_empty()
                    {
                        loaded.push(build_official_welcome_message());
                    }
                    spyjam_messages.set(loaded);
                }
            }
        });
    });

    let svc_play_helper = svc.clone();
    let play_track_now = move |track: Track| {
        crossfade_triggered_track.set(String::new());
        let svc_p = svc_play_helper.clone();
        let uid_now = active_user_id();
        if let Some(ref db) = svc_p.db {
            let _ = db.add_history(&uid_now, &track);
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
            rt.set_listening(Some(ListeningInfo {
                label: format!("{} — {}", track.title, track.artist),
                track: serde_json::to_value(&track).ok(),
                progress_secs: 0.0,
                updated_ms: now_millis(),
            }));
        }

        let src_kind = source_str(&track.source);
        status_note.set(format!("Đang phát: {} — {}", track.title, track.artist));
        current_time.set(0.0);
        duration.set(track.duration_secs as f64);

        if show_lyrics_drawer() {
            let t_name = track.title.clone();
            let a_name = track.artist.clone();
            let t_dur = if track.duration_secs > 0 { Some(track.duration_secs) } else { None };
            is_loading_lyrics.set(true);
            lyrics_lines.set(Vec::new());
            spawn(async move {
                match fetch_lyrics_native(&t_name, &a_name, t_dur).await {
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
            let is_yt = track.source == TrackSource::YouTube;
            let title_json = serde_json::to_string(&track.title).unwrap_or_else(|_| "\"\"".to_string());
            let artist_json = serde_json::to_string(&track.artist).unwrap_or_else(|_| "\"\"".to_string());
            current_track.set(Some(track));
            is_playing.set(true);
            let meta_js = if is_yt {
                format!(
                    "window.__spytifyPlayer && window.__spytifyPlayer.setMvMeta({title_json}, {artist_json});"
                )
            } else {
                String::new()
            };
            let js = format!(
                "{meta_js}window.__spytifyPlayer && window.__spytifyPlayer.play(\"{src_kind}\", {id_json}, {vol_val});"
            );
            let _ = document::eval(&js);
        }
    };

    let build_remote_state_snapshot = move || -> serde_json::Value {
        let rep = match queue().repeat_mode {
            RepeatMode::All => "all",
            RepeatMode::One => "one",
            RepeatMode::Off => "off",
        };
        serde_json::json!({
            "currentTrack": current_track(),
            "isPlaying": is_playing(),
            "currentTime": current_time(),
            "duration": duration(),
            "volume": volume(),
            "repeatMode": rep,
            "isShuffle": queue().is_shuffle,
            "activeDeviceId": active_user_id(),
            "activeDeviceName": "Spytify Ferrum Desktop",
            "timestamp": now_millis(),
        })
    };

    let svc_play_btn = svc.clone();
    let mut play_on_toggle = play_track_now.clone();
    let handle_toggle_play = move || {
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
    let handle_next = move || {
        if let Some(next) = queue.write().next_track() {
            play_next_cb(next);
        }
    };

    let mut play_prev_cb = play_track_now.clone();
    let handle_prev = move || {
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

    let svc_force_quit = svc.clone();
    let win_force_quit = win.clone();
    let handle_force_quit = move || {
        if let Some(ref rt) = svc_force_quit.rt_handle {
            rt.shutdown();
        }
        let _ = svc_force_quit.audio.stop();
        win_force_quit.close();
    };

    let win_close = win.clone();
    let quit_on_close = handle_force_quit.clone();
    let handle_close = move || {
        if close_to_tray() {
            win_close.window.set_visible(false);
            status_note.set("Spytify đang chạy ẩn dưới khay hệ thống.".to_string());
        } else {
            quit_on_close();
        }
    };

    // 250ms loop: Playback sync + Spy Jam events + Tray/Media Keys + Remote Control + Hero auto-rotate
    let svc_poll = svc.clone();
    let play_for_auto = play_track_now.clone();
    let toggle_sys_src = handle_toggle_play.clone();
    let next_sys_src = handle_next.clone();
    let prev_sys_src = handle_prev.clone();
    let vol_sys_src = apply_volume.clone();
    let sw_sys_src = switch_window_mode.clone();
    let win_sys_src = win.clone();
    let quit_sys_src = handle_force_quit.clone();
    use_future(move || {
        let svc_tick = svc_poll.clone();
        let mut play_auto = play_for_auto.clone();
        let mut toggle_sys = toggle_sys_src.clone();
        let mut next_sys = next_sys_src.clone();
        let mut prev_sys = prev_sys_src.clone();
        let mut vol_sys = vol_sys_src.clone();
        let mut sw_sys = sw_sys_src.clone();
        let win_sys = win_sys_src.clone();
        let quit_sys = quit_sys_src.clone();
        let svc_seek_rem = svc_poll.clone();
        let svc_pause_rem = svc_poll.clone();
        async move {
            let mut hero_tick_counter: u32 = 0;
            let mut presence_sync_ticks: u32 = 0;
            let mut remote_sync_ticks: u32 = 0;
            if show_tour() {
                let _ = document::eval("window.__spytifyTourOpen = true;");
            }
            loop {
                tokio::time::sleep(Duration::from_millis(250)).await;

                if let Some(act) = pending_sys_action() {
                    pending_sys_action.set(None);
                    match act {
                        "toggle" => toggle_sys(),
                        "next" => next_sys(),
                        "prev" => prev_sys(),
                        "show" => {
                            win_sys.window.set_visible(true);
                            win_sys.window.set_minimized(false);
                            win_sys.window.set_focus();
                            if window_mode() == WindowMode::Mini {
                                sw_sys(WindowMode::Full);
                            }
                        }
                        "mini" => {
                            win_sys.window.set_visible(true);
                            win_sys.window.set_minimized(false);
                            win_sys.window.set_focus();
                            sw_sys(WindowMode::Mini);
                        }
                        "quit" => quit_sys(),
                        _ => {}
                    }
                }

                // In-app keyboard shortcuts (Space, /, Ctrl+K, Ctrl+Arrows, M, Esc)
                if let Ok(keys_val) = document::eval(
                    "return window.__spytifyPlayer && window.__spytifyPlayer.popKeys ? window.__spytifyPlayer.popKeys() : [];",
                )
                .join::<serde_json::Value>()
                .await
                {
                    if let Some(arr) = keys_val.as_array() {
                        for k_val in arr {
                            match k_val.as_str().unwrap_or("") {
                                "toggle" => toggle_sys(),
                                "next" => next_sys(),
                                "prev" => prev_sys(),
                                "vol_up" => vol_sys((volume() + 0.05).min(1.0)),
                                "vol_down" => vol_sys((volume() - 0.05).max(0.0)),
                                "mute" => {
                                    if is_muted() {
                                        let restored = vol_before_mute().max(0.2);
                                        vol_sys(restored);
                                    } else {
                                        vol_before_mute.set(volume().max(0.2));
                                        vol_sys(0.0);
                                    }
                                }
                                "search" => {
                                    if window_mode() == WindowMode::Mini {
                                        sw_sys(WindowMode::Full);
                                    }
                                    is_search_expanded.set(true);
                                    if nav().current() != AppView::Search {
                                        nav.write().navigate(AppView::Search);
                                    }
                                    let _ = document::eval(
                                        "setTimeout(function(){var el=document.getElementById('spytify-search-input');if(el){el.focus();el.select();}}, 30);",
                                    );
                                }
                                "escape" => {
                                    is_menu_open.set(false);
                                    is_lang_menu_open.set(false);
                                    is_genre_menu_open.set(false);
                                    show_queue_drawer.set(false);
                                    show_lyrics_drawer.set(false);
                                    show_eq_modal.set(false);
                                    show_whats_new.set(false);
                                    show_create_album_modal.set(false);
                                    show_curate_album_modal.set(false);
                                    show_import_album_modal.set(false);
                                    artist_mix_modal.set(None);
                                    album_modal_track.set(None);
                                    show_auth_modal.set(false);
                                    show_remote_modal.set(false);
                                    show_update_modal.set(false);
                                    lightbox_image_url.set(None);
                                    if show_tour() {
                                        show_tour.set(false);
                                        let _ = document::eval("window.__spytifyTourOpen = false;");
                                        if let Some(ref db) = svc_tick.db {
                                            let _ = db.kv_set("ferrum_prefs", "onboarding_seen_version", CURRENT_FERRUM_VERSION);
                                        }
                                    }
                                }
                                "tour_next" | "tour_prev" => {
                                    if show_tour() {
                                        let steps = tour_steps();
                                        if !steps.is_empty() {
                                            let cur = tour_step_idx();
                                            let next_idx = if k_val.as_str() == Some("tour_prev") {
                                                cur.saturating_sub(1)
                                            } else if cur + 1 < steps.len() {
                                                cur + 1
                                            } else {
                                                show_tour.set(false);
                                                let _ = document::eval("window.__spytifyTourOpen = false;");
                                                if let Some(ref db) = svc_tick.db {
                                                    let _ = db.kv_set("ferrum_prefs", "onboarding_seen_version", CURRENT_FERRUM_VERSION);
                                                }
                                                cur
                                            };
                                            if show_tour() {
                                                tour_step_idx.set(next_idx);
                                                if let Some(ref st) = steps.get(next_idx) {
                                                    if let Some(v) = st.required_view {
                                                        nav.write().navigate(v);
                                                    }
                                                    if st.requires_queue_open {
                                                        show_queue_drawer.set(true);
                                                        tour_opened_queue.set(true);
                                                    } else if tour_opened_queue() {
                                                        show_queue_drawer.set(false);
                                                        tour_opened_queue.set(false);
                                                    }
                                                }
                                                tokio::time::sleep(Duration::from_millis(120)).await;
                                                tour_rect.set(measure_tour_step_rect(next_idx).await);
                                            }
                                        }
                                    }
                                }
                                _ => {}
                            }
                        }
                    }
                }

                if let Ok(pval) = document::eval(
                    "return window.__spytifyPlayer ? window.__spytifyPlayer.popPastedImages() : [];",
                )
                .join::<serde_json::Value>()
                .await
                {
                    if let Some(arr) = pval.as_array() {
                        for item in arr {
                            let target = item
                                .get("target")
                                .and_then(|v| v.as_str())
                                .unwrap_or("server");
                            if let Some(data_url) = item.get("dataUrl").and_then(|v| v.as_str()) {
                                if !data_url.is_empty() {
                                    if target == "dm" {
                                        pending_dm_image.set(Some(data_url.to_string()));
                                    } else {
                                        pending_chat_image.set(Some(data_url.to_string()));
                                    }
                                }
                            }
                        }
                    }
                }

                // Auto rotate Hero Showcase every 8s when not hovered
                hero_tick_counter += 1;
                if hero_tick_counter >= 32 {
                    hero_tick_counter = 0;
                    if !is_hero_paused() {
                        hero_index.set(hero_index().wrapping_add(1));
                    }
                }

                // Refresh live playback progress into Spy Jam presence every 10s
                presence_sync_ticks += 1;
                if presence_sync_ticks >= 40 {
                    presence_sync_ticks = 0;
                    if is_playing() {
                        if let (Some(ref rt), Some(ref tr)) = (&svc_tick.rt_handle, current_track()) {
                            rt.set_listening(Some(ListeningInfo {
                                label: format!("{} — {}", tr.title, tr.artist),
                                track: serde_json::to_value(tr).ok(),
                                progress_secs: current_time(),
                                updated_ms: now_millis(),
                            }));
                        }
                    }
                }

                // Broadcast Spytify Remote state every 5s when host enabled
                remote_sync_ticks += 1;
                if remote_sync_ticks >= 20 {
                    remote_sync_ticks = 0;
                    if remote_host_enabled() && is_playing() {
                        if let Some(ref rt) = svc_tick.rt_handle {
                            rt.broadcast_remote_state(build_remote_state_snapshot());
                        }
                    }
                }

                // Poll WebRTC Voice Bridge state while connected/connecting to a voice room or call
                if active_voice().is_some() {
                    if let Ok(vval) = document::eval(
                        "return window.__spytifyVoice ? window.__spytifyVoice.getState() : null;",
                    )
                    .join::<serde_json::Value>()
                    .await
                    {
                        if let Some(vobj) = vval.as_object() {
                            let v_conn = vobj
                                .get("connected")
                                .and_then(|v| v.as_bool())
                                .unwrap_or(false);
                            let v_ing = vobj
                                .get("connecting")
                                .and_then(|v| v.as_bool())
                                .unwrap_or(false);
                            voice_lk_connected.set(v_conn);
                            voice_lk_connecting.set(v_ing);
                            if let Some(sp_arr) = vobj.get("speakers").and_then(|v| v.as_array()) {
                                let sp_ids: Vec<String> = sp_arr
                                    .iter()
                                    .filter_map(|v| v.as_str().map(|s| s.to_string()))
                                    .collect();
                                voice_speaking_ids.set(sp_ids);
                            }
                            if let Some(p_arr) = vobj.get("participants").and_then(|v| v.as_array())
                            {
                                let parts: Vec<(String, String)> = p_arr
                                    .iter()
                                    .filter_map(|v| {
                                        let id = v.get("id")?.as_str()?.to_string();
                                        let nm = v
                                            .get("name")
                                            .and_then(|n| n.as_str())
                                            .unwrap_or(&id)
                                            .to_string();
                                        Some((id, nm))
                                    })
                                    .collect();
                                let has_remote = !parts.is_empty();
                                voice_lk_participants.set(parts);
                                if has_remote && outgoing_call_target().is_some() && !dm_call_connected() {
                                    dm_call_connected.set(true);
                                    let _ = document::eval(
                                        "window.__spytifyVoice && window.__spytifyVoice.stopRingtone();",
                                    );
                                }
                            }
                            if let Some(err) = vobj.get("error").and_then(|v| v.as_str()) {
                                if !err.is_empty() {
                                    spyjam_notice.set(err.to_string());
                                    let _ = document::eval(
                                        "window.__spytifyVoice && window.__spytifyVoice.clearError();",
                                    );
                                }
                            }
                            let v_scr = vobj
                                .get("screenSharing")
                                .and_then(|v| v.as_bool())
                                .unwrap_or(false);
                            voice_screen_sharing.set(v_scr);
                            let v_rem = vobj
                                .get("remoteScreenName")
                                .and_then(|v| v.as_str())
                                .unwrap_or("")
                                .to_string();
                            voice_remote_screen.set(v_rem);
                        }
                    }
                } else if voice_lk_connected() || voice_lk_connecting() || !voice_lk_participants().is_empty() {
                    voice_lk_connected.set(false);
                    voice_lk_connecting.set(false);
                    voice_speaking_ids.set(Vec::new());
                    voice_lk_participants.set(Vec::new());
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
                            RtEvent::ConnectionState(conn, _) => {
                                rt_connected.set(conn);
                            }
                            RtEvent::PeerPresence(peer) => {
                                if peer.id != svc_tick.user_id {
                                    let is_followed_peer =
                                        listening_along_peer_id().as_deref() == Some(peer.id.as_str());
                                    if is_followed_peer {
                                        if let Some(ref lt_val) = peer.listening_track {
                                            if let Some(tr) = parse_track_from_peer_value(lt_val) {
                                                let changed = current_track()
                                                    .map(|c| c.path_or_url != tr.path_or_url)
                                                    .unwrap_or(true);
                                                if changed {
                                                    let seek_to = compute_live_seek_secs(
                                                        peer.listening_progress_secs,
                                                        peer.listening_updated_ms,
                                                    );
                                                    play_auto(tr);
                                                    if seek_to > 2.0 {
                                                        spawn(async move {
                                                            tokio::time::sleep(Duration::from_millis(900)).await;
                                                            let _ = document::eval(&format!(
                                                                "window.__spytifyPlayer && window.__spytifyPlayer.seek({seek_to});"
                                                            ));
                                                        });
                                                    }
                                                }
                                            }
                                        }
                                    }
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
                            RtEvent::IncomingDm(dm) => {
                                if dm.receiver_id == svc_tick.user_id || dm.sender_id == svc_tick.user_id {
                                    save_dm_local(&svc_tick.db, &dm);
                                    let viewing_this_dm = spyjam_friends_mode()
                                        && active_dm_user().as_ref().map(|u| {
                                            u.id == dm.sender_id || u.id == dm.receiver_id
                                        }) == Some(true);
                                    if viewing_this_dm {
                                        let mut rows = dm_messages.write();
                                        if !rows.iter().any(|m| m.id == dm.id) {
                                            rows.push(dm);
                                        }
                                    } else if dm.sender_id != svc_tick.user_id {
                                        unread_dm_senders.write().insert(dm.sender_id.clone());
                                        status_note.set(format!(
                                            "Tin nhắn mới từ {}",
                                            dm.sender_display_name
                                        ));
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
                            RtEvent::IncomingCallInvite(inv) => {
                                if inv.target_user_id == svc_tick.user_id {
                                    let already_in_same_dm = inv.is_dm_call
                                        && active_voice().as_ref().map(|v| &v.1) == Some(&inv.channel_id);
                                    if already_in_same_dm {
                                        dm_call_connected.set(true);
                                        let _ = document::eval(
                                            "window.__spytifyVoice && window.__spytifyVoice.stopRingtone();",
                                        );
                                    } else {
                                        incoming_call.set(Some(inv));
                                        let _ = document::eval(
                                            "window.__spytifyVoice && window.__spytifyVoice.startRingtone('incoming');",
                                        );
                                    }
                                }
                            }
                            RtEvent::CallAccepted {
                                from_user_id,
                                channel_id,
                                is_dm_call,
                            } => {
                                if is_dm_call
                                    && from_user_id == svc_tick.user_id
                                    && active_voice().as_ref().map(|v| &v.1) == Some(&channel_id)
                                {
                                    dm_call_connected.set(true);
                                    let _ = document::eval(
                                        "window.__spytifyVoice && window.__spytifyVoice.stopRingtone();",
                                    );
                                }
                            }
                            RtEvent::CallDeclined {
                                from_user_id,
                                channel_id,
                                is_dm_call,
                                declined_by_name,
                            } => {
                                if from_user_id == svc_tick.user_id {
                                    if is_dm_call
                                        && active_voice().as_ref().map(|v| &v.1) == Some(&channel_id)
                                    {
                                        active_voice.set(None);
                                        dm_call_connected.set(false);
                                        outgoing_call_target.set(None);
                                        let _ = document::eval(
                                            "window.__spytifyVoice && (window.__spytifyVoice.stopRingtone(), window.__spytifyVoice.leave());",
                                        );
                                    }
                                    status_note.set(format!(
                                        "{declined_by_name} đã từ chối cuộc gọi."
                                    ));
                                }
                            }
                            RtEvent::CallCancelled {
                                target_user_id,
                                channel_id,
                                from_user_name,
                            } => {
                                if target_user_id == svc_tick.user_id {
                                    let matches_cur = incoming_call()
                                        .as_ref()
                                        .map(|c| channel_id.is_empty() || c.channel_id == channel_id)
                                        .unwrap_or(false);
                                    if matches_cur {
                                        incoming_call.set(None);
                                        let _ = document::eval(
                                            "window.__spytifyVoice && window.__spytifyVoice.stopRingtone();",
                                        );
                                        status_note.set(format!(
                                            "{from_user_name} đã hủy cuộc gọi."
                                        ));
                                    }
                                }
                            }
                            RtEvent::ServerInviteUpdate(inv) => {
                                if inv.target_user_id == svc_tick.user_id {
                                    let mut invs = incoming_server_invites.write();
                                    if !invs.iter().any(|x| x.server_id == inv.server_id) {
                                        invs.push(inv);
                                    }
                                }
                            }
                            RtEvent::WatchPartySync(wp) => {
                                let in_same_room = active_voice()
                                    .as_ref()
                                    .map(|v| v.0 == wp.room_id || v.1 == wp.room_id)
                                    .unwrap_or(false)
                                    || selected_server_id().as_deref() == Some(wp.room_id.as_str());
                                active_watch_party.set(Some(wp.clone()));
                                if in_same_room && !wp.video_id.is_empty() {
                                    let changed = current_track()
                                        .map(|c| c.path_or_url != wp.video_id)
                                        .unwrap_or(true);
                                    if changed {
                                        let seek_pos = wp.position_secs.max(0.0);
                                        play_auto(Track {
                                            id: format!("yt_{}", wp.video_id),
                                            title: wp.title.clone(),
                                            artist: format!("Watch Party • {}", wp.host_name),
                                            album: "Watch Party".to_string(),
                                            duration_secs: 0,
                                            path_or_url: wp.video_id.clone(),
                                            cover_art: Some(format!(
                                                "https://i.ytimg.com/vi/{}/hqdefault.jpg",
                                                wp.video_id
                                            )),
                                            source: TrackSource::YouTube,
                                            file_size_bytes: None,
                                        });
                                        show_mv_pip.set(true);
                                        let _ = document::eval(
                                            "window.__spytifyPlayer && window.__spytifyPlayer.setMvVisible(true);",
                                        );
                                        if seek_pos > 2.0 {
                                            spawn(async move {
                                                tokio::time::sleep(Duration::from_millis(900)).await;
                                                let _ = document::eval(&format!(
                                                    "window.__spytifyPlayer && window.__spytifyPlayer.seek({seek_pos});"
                                                ));
                                            });
                                        }
                                    }
                                }
                            }
                            RtEvent::RemoteCmd(cmd) => {
                                if remote_host_enabled() {
                                    match cmd {
                                        RemoteCommand::Play => {
                                            remote_last_cmd.set("PLAY".to_string());
                                            if !is_playing() {
                                                toggle_sys();
                                            }
                                        }
                                        RemoteCommand::Pause => {
                                            remote_last_cmd.set("PAUSE".to_string());
                                            if is_playing() {
                                                let is_loc = current_track().map(|t| t.source == TrackSource::Local).unwrap_or(false);
                                                if is_loc {
                                                    let _ = svc_pause_rem.audio.pause();
                                                } else {
                                                    let _ = document::eval("window.__spytifyPlayer && window.__spytifyPlayer.pause();");
                                                }
                                                is_playing.set(false);
                                            }
                                        }
                                        RemoteCommand::TogglePlay => {
                                            remote_last_cmd.set("TOGGLE_PLAY".to_string());
                                            toggle_sys();
                                        }
                                        RemoteCommand::Next => {
                                            remote_last_cmd.set("NEXT".to_string());
                                            next_sys();
                                        }
                                        RemoteCommand::Prev => {
                                            remote_last_cmd.set("PREV".to_string());
                                            prev_sys();
                                        }
                                        RemoteCommand::Seek(sec) => {
                                            remote_last_cmd.set(format!("SEEK {}s", sec as u64));
                                            current_time.set(sec);
                                            if current_track().map(|t| t.source == TrackSource::Local).unwrap_or(false) {
                                                let _ = svc_seek_rem.audio.seek(sec.max(0.0) as u64);
                                            } else {
                                                let _ = document::eval(&format!("window.__spytifyPlayer && window.__spytifyPlayer.seek({sec});"));
                                            }
                                        }
                                        RemoteCommand::SetVolume(vol) => {
                                            let norm = if vol > 1.0 { (vol / 100.0) as f32 } else { vol as f32 };
                                            remote_last_cmd.set(format!("VOLUME {}%", (norm * 100.0).round() as u32));
                                            vol_sys(norm);
                                        }
                                        RemoteCommand::PlayTrack(val) => {
                                            if let Some(tr) = parse_track_from_peer_value(&val) {
                                                remote_last_cmd.set(format!("PLAY {}", tr.title));
                                                play_auto(tr);
                                            }
                                        }
                                        RemoteCommand::RequestState => {
                                            remote_last_cmd.set("SYNC STATE".to_string());
                                        }
                                    }
                                    rt.broadcast_remote_state(build_remote_state_snapshot());
                                }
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
                            if let Some(mv_vis) = obj.get("mvVisible").and_then(|v| v.as_bool()) {
                                if show_mv_pip() != mv_vis {
                                    show_mv_pip.set(mv_vis);
                                }
                            }
                        }
                    }
                    let eff_cf =
                        compute_effective_crossfade_secs(crossfade_secs() as u32, duration());
                    let ct_now = current_time();
                    if ct_now < 2.0
                        && !crossfade_triggered_track().is_empty()
                        && crossfade_triggered_track() == tr.id
                        && !crossfade_in_active()
                    {
                        crossfade_triggered_track.set(String::new());
                    }
                    if is_playing() && eff_cf > 0.0 {
                        let dur_now = duration();
                        let base_vol = if is_muted() { 0.0f32 } else { volume() };
                        let fade_in_win = (eff_cf * 0.55).min(2.5);
                        if crossfade_in_active() && ct_now < fade_in_win {
                            let eff_v = base_vol * compute_crossfade_in_gain(ct_now, fade_in_win);
                            if tr.source == TrackSource::Local {
                                let _ = svc_tick.audio.set_volume(eff_v);
                            } else {
                                let _ = document::eval(&format!(
                                    "window.__spytifyPlayer && window.__spytifyPlayer.setVolume({eff_v});"
                                ));
                            }
                        } else if crossfade_in_active() && ct_now >= fade_in_win {
                            crossfade_in_active.set(false);
                            if crossfade_triggered_track() == tr.id {
                                crossfade_triggered_track.set(String::new());
                            }
                            if tr.source == TrackSource::Local {
                                let _ = svc_tick.audio.set_volume(base_vol);
                            } else {
                                let _ = document::eval(&format!(
                                    "window.__spytifyPlayer && window.__spytifyPlayer.setVolume({base_vol});"
                                ));
                            }
                        } else if dur_now > 10.0 {
                            let rem = dur_now - ct_now;
                            if rem > 0.0 && rem < eff_cf {
                                let eff_v = base_vol * compute_crossfade_out_gain(rem, eff_cf);
                                if tr.source == TrackSource::Local {
                                    let _ = svc_tick.audio.set_volume(eff_v);
                                } else {
                                    let _ = document::eval(&format!(
                                        "window.__spytifyPlayer && window.__spytifyPlayer.setVolume({eff_v});"
                                    ));
                                }
                                if rem <= 0.75 && crossfade_triggered_track() != tr.id {
                                    crossfade_triggered_track.set(tr.id.clone());
                                    crossfade_in_active.set(true);
                                    if should_crossfade_repeat_one(
                                        false,
                                        queue().repeat_mode,
                                        eff_cf,
                                    ) {
                                        current_time.set(0.0);
                                        if tr.source == TrackSource::Local {
                                            let _ = svc_tick.audio.seek(0);
                                        } else {
                                            let _ = document::eval(
                                                "window.__spytifyPlayer && window.__spytifyPlayer.seek(0);",
                                            );
                                        }
                                    } else if let Some(next) = queue.write().next_track_auto() {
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
        let uid_now = active_user_id();
        if let Some(ref db) = svc_fav.db {
            if let Ok(now_fav) = db.toggle_favorite(&uid_now, &track) {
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

    let svc_dl = svc.clone();
    let handle_download_track = move |track: Track| {
        if track.source == TrackSource::Local {
            status_note.set(if language() == "vi" {
                "Bài hát đã nằm trong nhạc máy tính.".to_string()
            } else {
                "Track is already in Local Music.".to_string()
            });
            return;
        }
        if downloading_track_id().is_some() {
            status_note.set(if language() == "vi" {
                "Đang tải một bài hát khác, vui lòng đợi...".to_string()
            } else {
                "Another download is already in progress...".to_string()
            });
            return;
        }
        let target_dir = local_folder_input().trim().to_string();
        let tr_c = track.clone();
        let db_dl = svc_dl.db.clone();
        downloading_track_id.set(Some(track.id.clone()));
        status_note.set(format!("Đang tải offline: {}...", track.title));
        spawn(async move {
            let custom = if target_dir.is_empty() {
                None
            } else {
                Some(target_dir.as_str())
            };
            match download_track_offline(&tr_c, custom).await {
                Ok(local_tr) => {
                    downloaded_track_ids.write().insert(tr_c.id.clone());
                    if let Some(parent_str) = PathBuf::from(&local_tr.path_or_url)
                        .parent()
                        .map(|p| p.to_string_lossy().to_string())
                    {
                        if local_folder_input().trim().is_empty() {
                            local_folder_input.set(parent_str.clone());
                            if let Some(ref db) = db_dl {
                                let _ = db.kv_set("ferrum_prefs", "local_dir", &parent_str);
                            }
                        }
                    }
                    {
                        let mut lt = local_tracks.write();
                        lt.retain(|x| x.id != local_tr.id && x.path_or_url != local_tr.path_or_url);
                        lt.insert(0, local_tr);
                    }
                    status_note.set(format!("Đã tải offline: {}", tr_c.title));
                }
                Err(e) => {
                    status_note.set(format!("Lỗi tải offline: {e}"));
                }
            }
            downloading_track_id.set(None);
        });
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
        let prev_view = nav().current();
        is_menu_open.set(false);
        is_lang_menu_open.set(false);
        is_genre_menu_open.set(false);
        table_filter.set(String::new());
        if target != AppView::Search && search_query().trim().is_empty() {
            is_search_expanded.set(false);
        }
        if target == AppView::SpyJam {
            sidebar_collapsed.set(true);
            if !user_minimized_player() {
                is_player_minimized.set(true);
            }
        } else if prev_view == AppView::SpyJam && !user_minimized_player() {
            is_player_minimized.set(false);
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

    let db_sdj_refresh = svc.db.clone();
    let refresh_smartdj_picks = move |mode_override: Option<&str>, bump_seed: bool| {
        let mode = mode_override
            .map(|s| s.to_string())
            .unwrap_or_else(|| smartdj_mode());
        if mode == "off" {
            smartdj_picks.set(Vec::new());
            return;
        }
        let seed = if bump_seed {
            let next_s = smartdj_seed().wrapping_add(1);
            smartdj_seed.set(next_s);
            next_s
        } else {
            smartdj_seed()
        };
        let recs = build_smartdj_recommendations(
            &mode,
            seed,
            &active_user_id(),
            db_sdj_refresh.as_ref(),
            &queue().tracks,
            &trending_tracks(),
            &favorites(),
            &local_tracks(),
            &history_tracks(),
        );
        smartdj_picks.set(recs);
    };

    let mut nav_for_tour = navigate_view.clone();
    let mut ref_sdj_tour = refresh_smartdj_picks.clone();
    let go_to_tour_step = move |idx: usize| {
        let steps = tour_steps();
        if steps.is_empty() {
            return;
        }
        let clamped = idx.min(steps.len() - 1);
        show_tour.set(true);
        tour_step_idx.set(clamped);
        let _ = document::eval("window.__spytifyTourOpen = true;");
        if let Some(step) = steps.get(clamped) {
            if let Some(v) = step.required_view {
                nav_for_tour(v);
            }
            if step.requires_queue_open {
                ref_sdj_tour(None, false);
                show_queue_drawer.set(true);
                tour_opened_queue.set(true);
            } else if tour_opened_queue() {
                show_queue_drawer.set(false);
                tour_opened_queue.set(false);
            }
        }
        spawn(async move {
            tokio::time::sleep(Duration::from_millis(130)).await;
            tour_rect.set(measure_tour_step_rect(clamped).await);
        });
    };

    let svc_tour_close = svc.clone();
    let close_tour = move || {
        show_tour.set(false);
        tour_rect.set(None);
        if tour_opened_queue() {
            show_queue_drawer.set(false);
            tour_opened_queue.set(false);
        }
        let _ = document::eval("window.__spytifyTourOpen = false;");
        if let Some(ref db) = svc_tour_close.db {
            let _ = db.kv_set("ferrum_prefs", "onboarding_seen_version", CURRENT_FERRUM_VERSION);
        }
    };

    let _logo_url = format!("{}/logo", protocol_origin());
    let spyjam_icon_url = format!(
        "data:image/png;base64,{}",
        base64::engine::general_purpose::STANDARD.encode(SPY_JAM_ICON_PNG)
    );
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
                        if let Some(ref cur_m) = cur {
                            {
                                let is_fav_m = favorite_ids().contains(&cur_m.id);
                                let tr_fav_m = cur_m.clone();
                                let mut fav_fn_m = toggle_favorite.clone();
                                rsx! {
                                    button {
                                        class: if is_fav_m { "ghost-icon-btn active" } else { "ghost-icon-btn" },
                                        style: "width:24px;height:24px;",
                                        title: if vi { "Yêu thích" } else { "Favorite" },
                                        onclick: move |_| fav_fn_m(tr_fav_m.clone()),
                                        SvgIcon { path_html: if is_fav_m { ICON_HEART_FILLED } else { ICON_HEART }, size: 12 }
                                    }
                                }
                            }
                        }
                        button {
                            class: "ghost-icon-btn",
                            style: "width:24px;height:24px;",
                            title: if vi { "Mở rộng" } else { "Expand" },
                            onclick: move |_| sw_full(WindowMode::Full),
                            SvgIcon { path_html: ICON_MAXIMIZE, size: 12 }
                        }
                        button {
                            class: "ghost-icon-btn",
                            style: "width:24px;height:24px;",
                            title: if vi { "Đóng Mini Player" } else { "Close Mini Player" },
                            onclick: {
                                let mut sw_close_m = switch_window_mode.clone();
                                move |_| sw_close_m(WindowMode::Full)
                            },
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
                            onclick: { let mut cb = handle_prev.clone(); move |_| cb() },
                            SvgIcon { path_html: ICON_SKIP_BACK, size: 14 }
                        }
                        button {
                            class: "circle-play-btn",
                            style: "width:32px;height:32px;",
                            onclick: { let mut cb = handle_toggle_play.clone(); move |_| cb() },
                            SvgIcon { path_html: if is_playing() { ICON_PAUSE } else { ICON_PLAY }, size: 14 }
                        }
                        button {
                            class: "ghost-icon-btn",
                            onclick: { let mut cb = handle_next.clone(); move |_| cb() },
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
    let win_title_drag_c = win.clone();
    let win_min = win.clone();
    let win_max = win.clone();
    let mut sw_mini_pb = switch_window_mode.clone();
    let mut nav_menu = navigate_view.clone();
    let mut nav_title = navigate_view.clone();
    let mut nav_browse = navigate_view.clone();
    let mut nav_prof = navigate_view.clone();
    let mut nav_local_btn = navigate_view.clone();
    let nav_sb_pick = navigate_view.clone();
    let db_sb_pick = svc.db.clone();
    let mut ref_sdj_pb = refresh_smartdj_picks.clone();
    let ref_sdj_mode_btn = refresh_smartdj_picks.clone();
    let ref_sdj_refresh_btn = refresh_smartdj_picks.clone();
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
                                onclick: {
                                    let mut sw_m_menu = switch_window_mode.clone();
                                    move |_| {
                                        is_menu_open.set(false);
                                        sw_m_menu(WindowMode::Mini);
                                    }
                                },
                                SvgIcon { path_html: ICON_MAXIMIZE, size: 15 }
                                span { {if vi { "Chế độ Mini Player" } else { "Mini Player Mode" }} }
                            }
                            button {
                                class: "dropdown-item",
                                onclick: move |_| {
                                    is_menu_open.set(false);
                                    show_remote_modal.set(true);
                                },
                                span { style: "color:var(--emerald);display:flex;", SvgIcon { path_html: ICON_SMARTPHONE, size: 15 } }
                                span { "Spytify Remote" }
                            }
                            button {
                                class: "dropdown-item",
                                onclick: move |_| {
                                    is_menu_open.set(false);
                                    auth_error.set(String::new());
                                    auth_success.set(String::new());
                                    show_auth_modal.set(true);
                                },
                                SvgIcon { path_html: ICON_LOCK, size: 15 }
                                span { {if is_guest_session() { if vi { "Đăng nhập tài khoản" } else { "Sign In" } } else { if vi { "Đổi tài khoản" } else { "Switch Account" } }} }
                            }
                            button {
                                class: "dropdown-item",
                                onclick: {
                                    let mut gt = go_to_tour_step.clone();
                                    move |_| {
                                        is_menu_open.set(false);
                                        gt(0);
                                    }
                                },
                                span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_COMPASS, size: 15 } }
                                span { {if vi { "Hướng dẫn tương tác" } else { "Interactive Tour" }} }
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
                            button {
                                class: "dropdown-item",
                                onclick: move |_| {
                                    is_menu_open.set(false);
                                    if let Err(e) = open_external_url("https://www.spytify.stream") {
                                        status_note.set(e);
                                    }
                                },
                                span { style: "color:#38bdf8;display:flex;", SvgIcon { path_html: ICON_EXTERNAL_LINK, size: 15 } }
                                span { {if vi { "Trang chủ Website Spytify" } else { "Spytify Website" }} }
                            }
                            div { class: "dropdown-sep" }
                            button {
                                class: "dropdown-item danger",
                                onclick: {
                                    let q_menu = handle_force_quit.clone();
                                    move |_| q_menu()
                                },
                                SvgIcon { path_html: ICON_LOGOUT, size: 15 }
                                span { {if vi { "Thoát ứng dụng" } else { "Quit Spytify" }} }
                            }
                        }
                    }
                    button {
                        class: "nav-circle-btn",
                        disabled: !nav().can_back(),
                        title: "Quay lại",
                        onclick: move |_| {
                            let prev = nav().current();
                            if let Some(next_v) = nav.write().back() {
                                if next_v == AppView::SpyJam {
                                    sidebar_collapsed.set(true);
                                    if !user_minimized_player() {
                                        is_player_minimized.set(true);
                                    }
                                } else if prev == AppView::SpyJam && !user_minimized_player() {
                                    is_player_minimized.set(false);
                                }
                            }
                        },
                        SvgIcon { path_html: ICON_CHEVRON_LEFT, size: 15 }
                    }
                    button {
                        class: "nav-circle-btn",
                        disabled: !nav().can_forward(),
                        title: "Tiến lên",
                        onclick: move |_| {
                            let prev = nav().current();
                            if let Some(next_v) = nav.write().forward() {
                                if next_v == AppView::SpyJam {
                                    sidebar_collapsed.set(true);
                                    if !user_minimized_player() {
                                        is_player_minimized.set(true);
                                    }
                                } else if prev == AppView::SpyJam && !user_minimized_player() {
                                    is_player_minimized.set(false);
                                }
                            }
                        },
                        SvgIcon { path_html: ICON_CHEVRON_RIGHT, size: 15 }
                    }
                    div {
                        class: "titlebar-drag",
                        onmousedown: move |_| win_title_drag_l.drag(),
                    }
                }

                div {
                    class: "titlebar-center",
                    onmousedown: move |_| win_title_drag_c.drag(),
                    button {
                        class: if cur_view == AppView::Home { "home-pill-btn active" } else { "home-pill-btn" },
                        title: "Trang chủ Spytify",
                        onmousedown: move |e| e.stop_propagation(),
                        onclick: move |_| {
                            is_search_expanded.set(false);
                            nav_title(AppView::Home);
                        },
                        SvgIcon { path_html: if cur_view == AppView::Home { ICON_HOME_FILLED } else { ICON_HOME }, size: 15 }
                    }

                    // Carpet-Unroll Search Pill
                    div {
                        class: "search-pill-slot",
                        "data-tour": "titlebar-search",
                        div {
                            class: "{search_wrap_class}",
                            onmousedown: move |e| e.stop_propagation(),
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
                                id: "spytify-search-input",
                                class: "search-pill-input",
                                placeholder: if vi { "Bạn muốn nghe gì?" } else { "What do you want to play?" },
                                value: "{search_query()}",
                                tabindex: if search_active { "0" } else { "-1" },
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
                    {
                        let rem_pill_cls = if remote_host_enabled() {
                            "titlebar-remote-pill active"
                        } else {
                            "titlebar-remote-pill"
                        };
                        let rem_pill_tip = if remote_host_enabled() {
                            if vi { "Spytify Remote: Đang bật (Bấm để xem cài đặt)" } else { "Spytify Remote: Active" }
                        } else if vi {
                            "Spytify Remote: Điều khiển nhạc trên máy tính từ xa"
                        } else {
                            "Spytify Remote: Control Desktop remotely"
                        };
                        rsx! {
                            button {
                                class: "{rem_pill_cls}",
                                title: "{rem_pill_tip}",
                                onclick: move |_| show_remote_modal.set(true),
                                span { class: "remote-pill-dot" }
                                span { "Remote" }
                            }
                        }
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
                    if is_guest_session() {
                        button {
                            class: "titlebar-login-btn",
                            onclick: move |_| {
                                auth_error.set(String::new());
                                auth_success.set(String::new());
                                show_auth_modal.set(true);
                            },
                            SvgIcon { path_html: ICON_LOCK, size: 12 }
                            span { {if vi { "Đăng nhập" } else { "Sign In" }} }
                        }
                    } else {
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
                        onclick: { let mut cb = handle_close.clone(); move |_| cb() },
                        SvgIcon { path_html: ICON_CLOSE, size: 14 }
                    }
                }
            }

            // ── Main Workspace ───────────────────────────────────────
            div {
                class: "workspace-body",

                aside {
                    class: if sidebar_collapsed() { "sidebar collapsed" } else { "sidebar" },
                    "data-tour": "sidebar-nav",

                    div {
                        class: "brand-header",
                        div {
                            class: "brand-left",
                            onclick: move |_| sidebar_collapsed.set(!sidebar_collapsed()),
                            div {
                                class: "brand-logo-box",
                                span {
                                    class: "brand-logo-mask",
                                    style: "-webkit-mask-image:url('{spyjam_icon_url}');mask-image:url('{spyjam_icon_url}');",
                                }
                            }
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
                            &format!("mask:{spyjam_icon_url}"),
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
                                title: if vi { "Chọn thư mục nhạc máy tính" } else { "Pick local music folder" },
                                onclick: {
                                    let db_save = db_sb_pick.clone();
                                    let nav_done = nav_sb_pick.clone();
                                    move |_| {
                                        let cur_dir = local_folder_input().trim().to_string();
                                        let db_s = db_save.clone();
                                        let mut nav_d = nav_done.clone();
                                        spawn(async move {
                                            if let Ok(Some(picked)) = tokio::task::spawn_blocking(move || {
                                                pick_folder_native(if cur_dir.is_empty() { None } else { Some(cur_dir.as_str()) })
                                            })
                                            .await
                                            {
                                                local_folder_input.set(picked.clone());
                                                if let Some(ref db) = db_s {
                                                    let _ = db.kv_set("ferrum_prefs", "local_dir", &picked);
                                                }
                                                let p = PathBuf::from(picked);
                                                if let Ok(found) = tokio::task::spawn_blocking(move || scan_local_audio_dir(&p)).await {
                                                    status_note.set(format!("Đã quét {} bài hát từ thư mục vừa chọn", found.len()));
                                                    local_tracks.set(found);
                                                }
                                                nav_d(AppView::Local);
                                            }
                                        });
                                    }
                                },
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
                    class: if cur_view == AppView::SpyJam || cur_view == AppView::Profile { "main-content spyjam-shell" } else { "main-content" },

                    match cur_view {
                        AppView::Home => {
                            let rank1_opt = top_list.first().cloned();
                            rsx! {
                                // Unified Smart DJ Header
                                div {
                                    class: "smartdj-header",
                                    "data-tour": "home-smartdj",
                                    div {
                                        div {
                                            class: "smartdj-meta-row",
                                            span {
                                                class: "smartdj-pill",
                                                SvgIcon { path_html: ICON_AUDIO_LINES, size: 13 }
                                                span { {if vi { "Trang chủ & Smart DJ" } else { "Home & Smart DJ" }} }
                                            }
                                            span {
                                                style: "font-size:11px;color:var(--text-muted);font-variant-numeric:tabular-nums;",
                                                {if vi { format!("Gợi ý cho {}", active_user_label()) } else { format!("Curated for {}", active_user_label()) }}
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
                                            style: "font-size:11px;color:var(--text-muted);font-variant-numeric:tabular-nums;",
                                            "{active_user_label()}"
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
                                                                                sources::audius::get_trending_audius(20).await
                                                                            } else {
                                                                                sources::youtube::search_youtube(&q_run).await
                                                                            };
                                                                            if let Ok(items) = res {
                                                                                let mapped: Vec<Track> = items.into_iter().take(20).map(search_result_to_track).collect();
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
                                                        sources::audius::get_trending_audius(20).await
                                                    } else {
                                                        sources::youtube::search_youtube(&gq).await
                                                    };
                                                    if let Ok(items) = res {
                                                        trending_tracks.set(items.into_iter().take(20).map(search_result_to_track).collect());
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

                                // Các bài hát chủ đề liên quan (Themed Collections)
                                div {
                                    class: "section-header",
                                    style: "margin-top:10px;",
                                    div {
                                        class: "section-title-group",
                                        span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_SPARKLES, size: 15 } }
                                        span { {if vi { "Các bài hát chủ đề liên quan" } else { "Curated Soundscapes" }} }
                                    }
                                    span { style: "font-size:11px;color:var(--text-muted);",
                                        {if vi { "Playlist theo tâm trạng & gu nhạc" } else { "Themed playlists" }}
                                    }
                                }
                                div {
                                    class: "themed-grid",
                                    for col in THEMED_COLLECTIONS {
                                        {
                                            let cat_k = col.category_key.to_string();
                                            let col_title = col.title.to_string();
                                            let p_col = play_track_now.clone();
                                            rsx! {
                                                button {
                                                    key: "thm_{col.id}",
                                                    class: "themed-card",
                                                    onclick: move |_| {
                                                        let ck = cat_k.clone();
                                                        let ttl = col_title.clone();
                                                        let mut p_run = p_col.clone();
                                                        active_genre.set(ck.clone());
                                                        is_loading_trending.set(true);
                                                        status_note.set(if vi {
                                                            format!("Đang mở chủ đề: {ttl}...")
                                                        } else {
                                                            format!("Loading collection: {ttl}...")
                                                        });
                                                        let q_str = GENRE_CATEGORIES
                                                            .iter()
                                                            .find(|(id, _, _)| *id == ck)
                                                            .map(|(_, _, q)| *q)
                                                            .unwrap_or("Top Hits 2025 official music")
                                                            .to_string();
                                                        spawn(async move {
                                                            let res = if ck == "audius" {
                                                                sources::audius::get_trending_audius(20).await
                                                            } else {
                                                                sources::youtube::search_youtube(&q_str).await
                                                            };
                                                            if let Ok(items) = res {
                                                                let mapped: Vec<Track> = items.into_iter().take(20).map(search_result_to_track).collect();
                                                                if !mapped.is_empty() {
                                                                    trending_tracks.set(mapped.clone());
                                                                    hero_index.set(0);
                                                                    if let Some(first) = queue.write().set_queue_and_play(mapped, 0) {
                                                                        p_run(first);
                                                                    }
                                                                }
                                                            }
                                                            is_loading_trending.set(false);
                                                        });
                                                    },
                                                    img { class: "themed-card-bg", src: "{col.cover}", alt: "{col.title}" }
                                                    div { class: "themed-card-scrim" }
                                                    div {
                                                        class: "themed-card-body",
                                                        div {
                                                            style: "display:flex;align-items:center;justify-content:space-between;width:100%;",
                                                            span { class: "themed-badge", "{col.badge}" }
                                                            span { class: "themed-play-btn", SvgIcon { path_html: ICON_PLAY, size: 14 } }
                                                        }
                                                        div {
                                                            div { style: "font-size:13.5px;font-weight:700;color:#fff;line-height:1.25;", "{col.title}" }
                                                            div { style: "font-size:11px;color:#d4d4d8;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;margin-top:3px;", "{col.desc}" }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Khám phá thịnh hành mở rộng (More Trending Discoveries)
                                if !is_loading_trending() && top_list.len() > 10 {
                                    div {
                                        class: "section-header",
                                        style: "margin-top:12px;",
                                        div {
                                            class: "section-title-group",
                                            SvgIcon { path_html: ICON_COMPASS, size: 15 }
                                            span { {if vi { "Khám phá thịnh hành mở rộng" } else { "More Trending Discoveries" }} }
                                        }
                                    }
                                    div {
                                        class: "discover-grid",
                                        for (d_off, item) in top_list.iter().skip(10).enumerate() {
                                            {
                                                let abs_idx = 10 + d_off;
                                                let d_list = top_list.clone();
                                                let mut p_disc = play_track_now.clone();
                                                let src_cls = source_badge_class(&item.source);
                                                let src_lbl = source_badge_label(&item.source);
                                                rsx! {
                                                    button {
                                                        key: "disc_{item.id}_{abs_idx}",
                                                        class: "discover-card",
                                                        onclick: move |_| {
                                                            if let Some(tr) = queue.write().set_queue_and_play(d_list.clone(), abs_idx) {
                                                                p_disc(tr);
                                                            }
                                                        },
                                                        div {
                                                            class: "discover-art",
                                                            if let Some(ref cov) = item.cover_art {
                                                                img { src: "{cov}" }
                                                            }
                                                            span {
                                                                class: "{src_cls}",
                                                                style: "position:absolute;top:7px;left:7px;",
                                                                "{src_lbl}"
                                                            }
                                                            span { class: "discover-play-btn", SvgIcon { path_html: ICON_PLAY, size: 13 } }
                                                        }
                                                        div {
                                                            style: "width:100%;min-width:0;",
                                                            div { class: "track-title", style: "font-size:12px;", "{item.title}" }
                                                            div { class: "track-artist", style: "font-size:10.5px;", "{item.artist}" }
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
                                    "data-tour": "albums-view",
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
                                                    style: "font-size:11px;color:var(--text-muted);font-variant-numeric:tabular-nums;margin-top:3px;",
                                                    {if vi { "Tạo Album, nhập từ YouTube / Spotify / SoundCloud & đĩa than 3 lớp" } else { "Create albums, import from YouTube / Spotify / SoundCloud & 3-layer vinyl covers" }}
                                                }
                                            }
                                        }
                                        div {
                                            style: "display:flex;align-items:center;gap:8px;flex-wrap:wrap;",
                                            button {
                                                class: "btn-secondary-pill",
                                                style: "padding:8px 14px;",
                                                onclick: move |_| {
                                                    import_album_url.set(String::new());
                                                    import_album_custom_title.set(String::new());
                                                    import_album_error.set(String::new());
                                                    import_album_status.set(String::new());
                                                    import_album_progress.set((0, 0, 0));
                                                    import_album_busy.set(false);
                                                    show_import_album_modal.set(true);
                                                },
                                                SvgIcon { path_html: ICON_LINK, size: 14 }
                                                span { {if vi { "Nhập từ Link" } else { "Import Link" }} }
                                            }
                                            button {
                                                class: "btn-secondary-pill",
                                                style: "padding:8px 14px;",
                                                onclick: move |_| {
                                                    curate_album_title.set(String::new());
                                                    curate_album_desc.set(String::new());
                                                    curate_album_search.set(String::new());
                                                    curate_selected_ids.set(HashSet::new());
                                                    show_curate_album_modal.set(true);
                                                },
                                                SvgIcon { path_html: ICON_FOLDER_PLUS, size: 14 }
                                                span { {if vi { "Chọn bài tạo Album" } else { "Select Tracks" }} }
                                            }
                                            button {
                                                class: "btn-primary-cta",
                                                style: "padding:9px 16px;",
                                                onclick: move |_| show_create_album_modal.set(true),
                                                SvgIcon { path_html: ICON_PLUS, size: 15 }
                                                span { {if vi { "Tạo Album mới" } else { "Create New Album" }} }
                                            }
                                        }
                                    }

                                    if let Some(alb) = active_alb {
                                        {
                                            let alb_id_del = alb.id.clone();
                                            let alb_id_ren = alb.id.clone();
                                            let alb_tracks = alb.tracks.clone();
                                            let (hero_cov, layer2_cov, layer3_cov) = get_album_cover_layers(&alb);
                                            let shown_alb = filter_and_sort_tracks(&alb_tracks, &table_filter(), table_sort());
                                            let alb_desc = alb.description.clone().unwrap_or_else(|| {
                                                if vi { format!("{} bài hát • Lưu cục bộ SQLite", alb_tracks.len()) } else { format!("{} tracks • Stored in SQLite", alb_tracks.len()) }
                                            });
                                            rsx! {
                                                div {
                                                    class: "album-hero-shell",
                                                    if let Some(ref bg_c) = hero_cov {
                                                        img { class: "album-hero-backdrop", src: "{bg_c}" }
                                                    }
                                                    div { class: "album-hero-grad" }
                                                    div {
                                                        class: "album-hero-inner",
                                                        div {
                                                            class: "vinyl-stage vinyl-stage-lg",
                                                            title: "{alb.title}",
                                                            div {
                                                                class: "vinyl-layer-3",
                                                                if let Some(ref c3) = layer3_cov {
                                                                    img { src: "{c3}" }
                                                                }
                                                            }
                                                            div {
                                                                class: "vinyl-layer-2",
                                                                if let Some(ref c2) = layer2_cov {
                                                                    img { src: "{c2}" }
                                                                }
                                                            }
                                                            div {
                                                                class: "vinyl-disc-wrap",
                                                                div {
                                                                    class: "spytify-vinyl-disc",
                                                                    div { class: "vinyl-grooves" }
                                                                    div {
                                                                        class: "vinyl-label",
                                                                        if let Some(ref c1) = hero_cov {
                                                                            img { src: "{c1}" }
                                                                        }
                                                                        span { class: "vinyl-spindle" }
                                                                    }
                                                                }
                                                                div { class: "vinyl-sheen" }
                                                            }
                                                            div {
                                                                class: "vinyl-front",
                                                                if let Some(ref cov) = hero_cov {
                                                                    img { src: "{cov}" }
                                                                } else {
                                                                    span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_DISC, size: 42 } }
                                                                }
                                                            }
                                                        }
                                                        div {
                                                            style: "flex:1;min-width:220px;",
                                                            div { style: "font-size:10.5px;font-weight:800;letter-spacing:0.08em;color:var(--accent);text-transform:uppercase;margin-bottom:6px;", "SPYTIFY ALBUM" }
                                                            if is_renaming_album() {
                                                                div {
                                                                    style: "display:flex;gap:8px;align-items:center;",
                                                                    input {
                                                                        class: "plain-input",
                                                                        style: "max-width:280px;",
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
                                                                                persist_albums(&svc_ren_alb.db, &active_user_id(), &w);
                                                                            }
                                                                            is_renaming_album.set(false);
                                                                        },
                                                                        SvgIcon { path_html: ICON_CHECK, size: 13 }
                                                                        span { {if vi { "Lưu" } else { "Save" }} }
                                                                    }
                                                                }
                                                            } else {
                                                                h3 { style: "font-size:26px;font-weight:800;line-height:1.15;color:#fff;", "{alb.title}" }
                                                            }
                                                            p { style: "font-size:12px;color:#d4d4d8;margin-top:6px;", "{alb_desc}" }
                                                            div { style: "font-size:11px;color:var(--text-muted);margin-top:4px;font-variant-numeric:tabular-nums;", "{alb_tracks.len()} bài hát" }
                                                            div {
                                                                style: "display:flex;align-items:center;gap:8px;flex-wrap:wrap;margin-top:14px;",
                                                                if !alb_tracks.is_empty() {
                                                                    button {
                                                                        class: "btn-primary-cta",
                                                                        style: "padding:8px 15px;",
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
                                                                    button {
                                                                        class: "btn-secondary-pill",
                                                                        onclick: {
                                                                            let mut p = play_track_now.clone();
                                                                            let q_list = alb_tracks.clone();
                                                                            move |_| {
                                                                                let mut shuf = q_list.clone();
                                                                                let mut seed = now_millis().max(1);
                                                                                for i in (1..shuf.len()).rev() {
                                                                                    seed ^= seed >> 12;
                                                                                    seed ^= seed << 25;
                                                                                    seed ^= seed >> 27;
                                                                                    let j = (seed as usize) % (i + 1);
                                                                                    shuf.swap(i, j);
                                                                                }
                                                                                if let Some(tr) = queue.write().set_queue_and_play(shuf, 0) {
                                                                                    p(tr);
                                                                                }
                                                                            }
                                                                        },
                                                                        SvgIcon { path_html: ICON_SHUFFLE, size: 13 }
                                                                        span { {if vi { "Trộn phát" } else { "Shuffle" }} }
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
                                                                        let uid_now = active_user_id();
                                                                        let mut w = albums.write();
                                                                        w.retain(|a| a.id != alb_id_del);
                                                                        persist_albums(&svc_del_alb.db, &uid_now, &w);
                                                                        record_deleted_album_id(&svc_del_alb.db, &uid_now, &alb_id_del);
                                                                        let cfg_del = svc_del_alb.cloud_cfg.clone();
                                                                        let aid_c = alb_id_del.clone();
                                                                        spawn(async move {
                                                                            let _ = cloud_delete_album(cfg_del, &uid_now, &aid_c).await;
                                                                        });
                                                                        selected_album_id.set(None);
                                                                        is_renaming_album.set(false);
                                                                    },
                                                                    SvgIcon { path_html: ICON_TRASH, size: 13 }
                                                                    span { {if vi { "Xóa Album" } else { "Delete" }} }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                                if alb_tracks.is_empty() {
                                                    p { style: "color:var(--text-muted);padding:14px;", "Album \"{alb.title}\" chưa có bài nào. Bấm nút `+` ở cạnh bài hát bất kỳ để thêm!" }
                                                } else {
                                                    {render_track_toolbar(table_filter, table_sort, alb_tracks.len(), vi)}
                                                    {
                                                        let can_reorder_alb = table_filter().trim().is_empty() && table_sort() == TrackSortMode::Default;
                                                        rsx! {
                                                            div {
                                                                class: "track-table",
                                                                onmouseup: move |_| {
                                                                    drag_album_from.set(None);
                                                                    drag_album_over.set(None);
                                                                },
                                                                onmouseleave: move |_| {
                                                                    drag_album_from.set(None);
                                                                    drag_album_over.set(None);
                                                                },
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
                                                                        let is_lossless = tr.source == TrackSource::Local || downloaded_track_ids().contains(&tr.id);
                                                                        let list_click = shown_alb.clone();
                                                                        let tr_fav = tr.clone();
                                                                        let tid_rem = tr.id.clone();
                                                                        let aid_rem = alb.id.clone();
                                                                        let aid_drop = alb.id.clone();
                                                                        let mut play_fn = play_track_now.clone();
                                                                        let mut fav_fn = toggle_favorite.clone();
                                                                        let svc_r = svc_rem_tr.clone();
                                                                        let svc_drop = svc_rem_tr.clone();
                                                                        let is_dragging = drag_album_from() == Some(idx);
                                                                        let is_drag_over = drag_album_over() == Some(idx) && drag_album_from().is_some() && !is_dragging;
                                                                        let row_cls = if is_drag_over {
                                                                            if is_active { "track-grid-row active drag-over-row" } else { "track-grid-row drag-over-row" }
                                                                        } else if is_dragging {
                                                                            if is_active { "track-grid-row active dragging-row" } else { "track-grid-row dragging-row" }
                                                                        } else if is_active {
                                                                            "track-grid-row active"
                                                                        } else {
                                                                            "track-grid-row"
                                                                        };
                                                                        rsx! {
                                                                            div {
                                                                                key: "alb_tr_{tr.id}_{idx}",
                                                                                class: "{row_cls}",
                                                                                onmouseenter: move |_| {
                                                                                    if can_reorder_alb && drag_album_from().is_some() {
                                                                                        drag_album_over.set(Some(idx));
                                                                                    }
                                                                                },
                                                                                onmouseup: move |_| {
                                                                                    if can_reorder_alb {
                                                                                        if let Some(from_idx) = drag_album_from() {
                                                                                            if from_idx != idx {
                                                                                                let mut w = albums.write();
                                                                                                if let Some(a) = w.iter_mut().find(|a| a.id == aid_drop) {
                                                                                                    reorder_vec(&mut a.tracks, from_idx, idx);
                                                                                                }
                                                                                                persist_albums(&svc_drop.db, &active_user_id(), &w);
                                                                                            }
                                                                                        }
                                                                                    }
                                                                                    drag_album_from.set(None);
                                                                                    drag_album_over.set(None);
                                                                                },
                                                                                onclick: move |_| {
                                                                                    if let Some(picked) = queue.write().set_queue_and_play(list_click.clone(), idx) {
                                                                                        play_fn(picked);
                                                                                    }
                                                                                },
                                                                                div {
                                                                                    style: "display:flex;align-items:center;justify-content:center;gap:2px;",
                                                                                    if can_reorder_alb {
                                                                                        span {
                                                                                            class: "drag-handle",
                                                                                            title: if vi { "Kéo để đổi thứ tự" } else { "Drag to reorder" },
                                                                                            onmousedown: move |e| {
                                                                                                e.stop_propagation();
                                                                                                drag_album_from.set(Some(idx));
                                                                                                drag_album_over.set(Some(idx));
                                                                                            },
                                                                                            SvgIcon { path_html: ICON_GRIP_VERTICAL, size: 12 }
                                                                                        }
                                                                                    }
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
                                                                            if is_lossless {
                                                                                span {
                                                                                    class: "lossless-badge",
                                                                                    SvgIcon { path_html: ICON_CHECK_CIRCLE, size: 11 }
                                                                                    span { "LOSSLESS" }
                                                                                }
                                                                            } else {
                                                                                span { class: "{source_badge_class(&tr.source)}", "{source_badge_label(&tr.source)}" }
                                                                            }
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
                                                                                    persist_albums(&svc_r.db, &active_user_id(), &w);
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
                                                style: "font-size:12px;color:var(--text-muted);max-width:360px;line-height:1.5;",
                                                {if vi { "Hãy tạo Album đầu tiên hoặc nhập trực tiếp từ link YouTube, Spotify, SoundCloud." } else { "Create your first album or import directly from a YouTube, Spotify, or SoundCloud link." }}
                                            }
                                            div {
                                                style: "display:flex;gap:10px;flex-wrap:wrap;justify-content:center;margin-top:8px;",
                                                button {
                                                    class: "btn-secondary-pill",
                                                    style: "padding:10px 18px;font-size:12px;",
                                                    onclick: move |_| {
                                                        import_album_url.set(String::new());
                                                        import_album_custom_title.set(String::new());
                                                        import_album_error.set(String::new());
                                                        import_album_status.set(String::new());
                                                        import_album_progress.set((0, 0, 0));
                                                        import_album_busy.set(false);
                                                        show_import_album_modal.set(true);
                                                    },
                                                    SvgIcon { path_html: ICON_LINK, size: 14 }
                                                    span { {if vi { "Nhập từ Link" } else { "Import Link" }} }
                                                }
                                                button {
                                                    class: "btn-primary-cta",
                                                    style: "padding:10px 20px;font-size:12px;text-transform:uppercase;letter-spacing:0.06em;",
                                                    onclick: move |_| show_create_album_modal.set(true),
                                                    SvgIcon { path_html: ICON_PLUS, size: 14 }
                                                    span { {if vi { "Tạo Album ngay" } else { "Create Album Now" }} }
                                                }
                                            }
                                        }
                                    } else {
                                        div {
                                            class: "album-grid",
                                            for alb in albs.iter() {
                                                {
                                                    let aid = alb.id.clone();
                                                    let aid_del = alb.id.clone();
                                                    let (cov1, cov2, cov3) = get_album_cover_layers(alb);
                                                    let alb_tr = alb.tracks.clone();
                                                    let mut p = play_track_now.clone();
                                                    let svc_dc = svc_del_card.clone();
                                                    rsx! {
                                                        div {
                                                            key: "card_{alb.id}",
                                                            class: "album-card",
                                                            onclick: move |_| selected_album_id.set(Some(aid.clone())),
                                                            div {
                                                                class: "vinyl-stage",
                                                                div {
                                                                    class: "vinyl-layer-3",
                                                                    if let Some(ref c3) = cov3 {
                                                                        img { src: "{c3}" }
                                                                    }
                                                                }
                                                                div {
                                                                    class: "vinyl-layer-2",
                                                                    if let Some(ref c2) = cov2 {
                                                                        img { src: "{c2}" }
                                                                    }
                                                                }
                                                                div {
                                                                    class: "vinyl-disc-wrap",
                                                                    div {
                                                                        class: "spytify-vinyl-disc",
                                                                        div { class: "vinyl-grooves" }
                                                                        div {
                                                                            class: "vinyl-label",
                                                                            if let Some(ref c1) = cov1 {
                                                                                img { src: "{c1}" }
                                                                            }
                                                                            span { class: "vinyl-spindle" }
                                                                        }
                                                                    }
                                                                    div { class: "vinyl-sheen" }
                                                                }
                                                                div {
                                                                    class: "vinyl-front",
                                                                    if let Some(ref c_url) = cov1 {
                                                                        img { src: "{c_url}" }
                                                                    } else {
                                                                        span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_DISC, size: 36 } }
                                                                    }
                                                                    button {
                                                                        class: "album-card-del",
                                                                        title: if vi { "Xóa Album này" } else { "Delete album" },
                                                                        onclick: move |e| {
                                                                            e.stop_propagation();
                                                                            let uid_now = active_user_id();
                                                                            let mut w = albums.write();
                                                                            w.retain(|a| a.id != aid_del);
                                                                            persist_albums(&svc_dc.db, &uid_now, &w);
                                                                            record_deleted_album_id(&svc_dc.db, &uid_now, &aid_del);
                                                                            let cfg_del = svc_dc.cloud_cfg.clone();
                                                                            let aid_c = aid_del.clone();
                                                                            spawn(async move {
                                                                                let _ = cloud_delete_album(cfg_del, &uid_now, &aid_c).await;
                                                                            });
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
                                                                    span { class: "album-count-badge", "{alb.tracks.len()} bài" }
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
                                    button {
                                        class: "settings-btn-sec",
                                        onclick: {
                                            let db_br = svc.db.clone();
                                            move |_| {
                                                let cur_dir = local_folder_input().trim().to_string();
                                                let db_save = db_br.clone();
                                                spawn(async move {
                                                    if let Ok(Some(picked)) = tokio::task::spawn_blocking(move || {
                                                        pick_folder_native(if cur_dir.is_empty() { None } else { Some(cur_dir.as_str()) })
                                                    })
                                                    .await
                                                    {
                                                        local_folder_input.set(picked.clone());
                                                        if let Some(ref db) = db_save {
                                                            let _ = db.kv_set("ferrum_prefs", "local_dir", &picked);
                                                        }
                                                        let p = PathBuf::from(picked);
                                                        if let Ok(found) = tokio::task::spawn_blocking(move || scan_local_audio_dir(&p)).await {
                                                            status_note.set(format!("Đã quét {} bài hát từ thư mục vừa chọn", found.len()));
                                                            local_tracks.set(found);
                                                        }
                                                    }
                                                });
                                            }
                                        },
                                        SvgIcon { path_html: ICON_FOLDER_OPEN, size: 14 }
                                        span { {if vi { "Chọn thư mục" } else { "Browse" }} }
                                    }
                                    button {
                                        class: "settings-btn-sec",
                                        title: if vi { "Mở trong Explorer" } else { "Open in Explorer" },
                                        onclick: move |_| {
                                            if let Err(e) = open_folder_in_explorer(&local_folder_input()) {
                                                status_note.set(e);
                                            }
                                        },
                                        SvgIcon { path_html: ICON_EXTERNAL_LINK, size: 14 }
                                        span { {if vi { "Mở" } else { "Open" }} }
                                    }
                                }
                                if list.is_empty() {
                                    p { style: "color:var(--text-muted);padding:12px;", {if vi { "Chưa thấy file nhạc trong thư mục này." } else { "No audio files found in this folder." }} }
                                } else {
                                    {render_track_toolbar(table_filter, table_sort, list.len(), vi)}
                                    {render_track_table(&shown, &cur_track, is_playing(), true, false, Some(table_sort), vi, &favorite_ids(), queue, downloading_track_id().as_deref(), &downloaded_track_ids(), play_track_now.clone(), toggle_favorite.clone(), open_add_to_album.clone(), handle_download_track.clone())}
                                }
                            }
                        }

                        AppView::Profile => {
                            let stats_snap = disk_cache_stats();
                            let svc_pref_accent = svc.clone();
                            let svc_pref_theme = svc.clone();
                            let svc_pref_lang = svc.clone();
                            let svc_pref_prof = svc.clone();
                            let svc_pref_bio = svc.clone();
                            let svc_pref_av = svc.clone();
                            let svc_pref_cf = svc.clone();
                            let svc_clear = svc.clone();
                            let cur_tab = settings_tab();
                            let sq_lower = settings_search().trim().to_lowercase();
                            let play_hist = play_track_now.clone();
                            let mut apply_vol_settings = apply_volume.clone();
                            let vol_now_pct = (volume() * 100.0).round() as u32;
                            let cf_now = crossfade_secs();
                            let is_live_cloud = svc.cloud_cfg.is_supabase_ready();
                            let hist_snap = history_tracks();
                            let user_items: [(&str, &str, &str); 3] = [
                                ("account", ICON_USER, if vi { "Tài khoản của tôi" } else { "My Account" }),
                                ("appearance", ICON_PALETTE, if vi { "Hồ sơ & Giao diện" } else { "Profile & Appearance" }),
                                ("status", ICON_SHIELD_CHECK, if vi { "Trạng thái tài khoản" } else { "Account Status" }),
                            ];
                            let app_items: [(&str, &str, &str); 6] = [
                                ("playback", ICON_HEADPHONES, if vi { "Phát nhạc & Âm thanh" } else { "Playback & Audio" }),
                                ("storage", ICON_HARD_DRIVE, if vi { "Tải xuống & Lưu trữ" } else { "Downloads & Storage" }),
                                ("cloud", ICON_CLOUD, if vi { "Đồng bộ & Sao lưu" } else { "Cloud Sync & Backup" }),
                                ("system", ICON_ZAP, if vi { "Hệ thống & Cập nhật" } else { "System & Updates" }),
                                ("language", ICON_GLOBE, if vi { "Ngôn ngữ" } else { "Language" }),
                                ("history", ICON_HISTORY, if vi { "Lịch sử & Thống kê" } else { "History & Stats" }),
                            ];

                            rsx! {
                                div {
                                    class: "settings-shell",

                                    // Left Discord Settings Sidebar
                                    aside {
                                        class: "settings-sidebar",
                                        div {
                                            class: "settings-sidebar-scroll",
                                            button {
                                                class: "settings-profile-mini",
                                                onclick: move |_| {
                                                    settings_tab.set("appearance".to_string());
                                                    let _ = document::eval("var el=document.getElementById('settings-sec-appearance'); if(el) el.scrollIntoView({behavior:'smooth',block:'start'});");
                                                },
                                                div {
                                                    class: "player-art",
                                                    style: "width:36px;height:36px;border-radius:10px;",
                                                    if let Some(ref av_src) = effective_avatar_src {
                                                        img { src: "{av_src}" }
                                                    } else {
                                                        SvgIcon { path_html: ICON_USER, size: 17 }
                                                    }
                                                }
                                                div {
                                                    class: "track-meta",
                                                    div { style: "font-size:12px;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "{profile_name()}" }
                                                    div { style: "font-size:11px;color:var(--text-muted);display:flex;align-items:center;gap:4px;margin-top:2px;",
                                                        SvgIcon { path_html: ICON_EDIT, size: 10 }
                                                        span { {if vi { "Chỉnh sửa hồ sơ" } else { "Edit Profile" }} }
                                                    }
                                                }
                                            }

                                            div {
                                                class: "settings-search-box",
                                                span {
                                                    style: "position:absolute;left:10px;color:#71717a;display:flex;pointer-events:none;",
                                                    SvgIcon { path_html: ICON_SEARCH, size: 13 }
                                                }
                                                input {
                                                    class: "settings-search-input",
                                                    placeholder: if vi { "Tìm cài đặt..." } else { "Search settings..." },
                                                    value: "{settings_search()}",
                                                    oninput: move |e| settings_search.set(e.value()),
                                                }
                                                if !settings_search().is_empty() {
                                                    button {
                                                        style: "position:absolute;right:8px;color:#71717a;display:flex;",
                                                        onclick: move |_| settings_search.set(String::new()),
                                                        SvgIcon { path_html: ICON_CLOSE, size: 13 }
                                                    }
                                                }
                                            }

                                            div {
                                                div { class: "settings-nav-group-label", {if vi { "NGƯỜI DÙNG" } else { "USER SETTINGS" }} }
                                                for (key_s, icon_svg, lbl) in user_items {
                                                    if sq_lower.is_empty() || lbl.to_lowercase().contains(&sq_lower) {
                                                        {
                                                            let is_cur = cur_tab == key_s;
                                                            let ks = key_s.to_string();
                                                            rsx! {
                                                                button {
                                                                    key: "{key_s}",
                                                                    class: if is_cur { "settings-nav-item active" } else { "settings-nav-item" },
                                                                    onclick: move |_| {
                                                                        settings_tab.set(ks.clone());
                                                                        let _ = document::eval(&format!(
                                                                            "var el=document.getElementById('settings-sec-{ks}'); if(el) el.scrollIntoView({{behavior:'smooth',block:'start'}});"
                                                                        ));
                                                                    },
                                                                    span { style: if is_cur { "color:var(--accent);display:flex;" } else { "display:flex;" }, SvgIcon { path_html: icon_svg, size: 14 } }
                                                                    span { "{lbl}" }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            div {
                                                div { class: "settings-nav-group-label", {if vi { "ỨNG DỤNG" } else { "APP SETTINGS" }} }
                                                for (key_s, icon_svg, lbl) in app_items {
                                                    if sq_lower.is_empty() || lbl.to_lowercase().contains(&sq_lower) {
                                                        {
                                                            let is_cur = cur_tab == key_s;
                                                            let ks = key_s.to_string();
                                                            rsx! {
                                                                button {
                                                                    key: "{key_s}",
                                                                    class: if is_cur { "settings-nav-item active" } else { "settings-nav-item" },
                                                                    onclick: move |_| {
                                                                        settings_tab.set(ks.clone());
                                                                        let _ = document::eval(&format!(
                                                                            "var el=document.getElementById('settings-sec-{ks}'); if(el) el.scrollIntoView({{behavior:'smooth',block:'start'}});"
                                                                        ));
                                                                    },
                                                                    span { style: if is_cur { "color:var(--accent);display:flex;" } else { "display:flex;" }, SvgIcon { path_html: icon_svg, size: 14 } }
                                                                    span { "{lbl}" }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        div {
                                            class: "settings-sidebar-footer",
                                            div {
                                                style: "font-size:11px;color:var(--text-muted);display:flex;align-items:center;justify-content:space-between;",
                                                span { "Spytify Ferrum" }
                                                span { style: "font-variant-numeric:tabular-nums;", "v0.2-ferrum" }
                                            }
                                        }
                                    }

                                    // Right Scrollable Single-Page Discord Settings Pane
                                    div {
                                        class: "settings-content",
                                        div {
                                            class: "settings-container",

                                            section {
                                                id: "settings-sec-account",
                                                class: "settings-section",
                                                div {
                                                    h2 { class: "settings-section-title", {if vi { "Tài khoản của tôi" } else { "My Account" }} }
                                                    p { class: "settings-section-sub", {if vi { "Quản lý danh tính Đặc vụ, tiểu sử và trạng thái phiên đăng nhập cục bộ." } else { "Manage your agent identity, bio, and local account session." }} }
                                                }
                                                div {
                                                    class: "settings-panel",
                                                    div {
                                                        class: "settings-row",
                                                        div {
                                                            div { style: "font-size:11px;color:var(--text-muted);", {if vi { "Tên người dùng" } else { "Username" }} }
                                                            div { style: "font-size:13px;font-weight:600;margin-top:2px;", "{active_user_label()}" }
                                                            if let Some(ref em) = active_email() {
                                                                div { style: "font-size:11px;color:var(--text-muted);margin-top:2px;", "{em}" }
                                                            }
                                                        }
                                                        div {
                                                            style: "display:flex;align-items:center;gap:6px;",
                                                            button {
                                                                class: "settings-btn-sec",
                                                                onclick: move |_| {
                                                                    auth_error.set(String::new());
                                                                    auth_success.set(String::new());
                                                                    show_auth_modal.set(true);
                                                                },
                                                                {if is_guest_session() { if vi { "Đăng nhập" } else { "Sign In" } } else { if vi { "Đổi tài khoản" } else { "Switch Account" } }}
                                                            }
                                                            if !is_guest_session() {
                                                                button {
                                                                    class: "settings-btn-sec",
                                                                    style: "color:#fb7185;border-color:rgba(244,63,94,0.28);",
                                                                    onclick: {
                                                                        let svc_lo = svc.clone();
                                                                        move |_| {
                                                                            if let Some(ref db) = svc_lo.db {
                                                                                let _ = db.kv_set("ferrum_auth", "active_user_id", "guest");
                                                                                favorites.set(db.get_favorites("guest").unwrap_or_default());
                                                                                favorite_ids.set(favorites().iter().map(|t| t.id.clone()).collect());
                                                                                history_tracks.set(Vec::new());
                                                                                albums.set(db.kv_get("ferrum_albums", "guest").ok().flatten().and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default());
                                                                            }
                                                                            active_user_id.set("guest".to_string());
                                                                            active_username.set("guest".to_string());
                                                                            active_user_label.set("@guest".to_string());
                                                                            active_email.set(None);
                                                                            is_guest_session.set(true);
                                                                            totp_enabled.set(false);
                                                                            totp_setup_secret.set(None);
                                                                            totp_code_input.set(String::new());
                                                                            totp_feedback.set(String::new());
                                                                            profile_name.set("Spytify Listener".to_string());
                                                                            if let Some(ref rt) = svc_lo.rt_handle {
                                                                                rt.update_identity("guest".to_string(), "guest".to_string(), "Spytify Listener".to_string());
                                                                                rt.set_remote_host(false, "Spytify Ferrum Desktop".to_string());
                                                                            }
                                                                            remote_host_enabled.set(false);
                                                                            status_note.set(if vi { "Đã đăng xuất về chế độ khách.".to_string() } else { "Signed out to guest session.".to_string() });
                                                                        }
                                                                    },
                                                                    {if vi { "Đăng xuất" } else { "Sign Out" }}
                                                                }
                                                            }
                                                        }
                                                    }
                                                    div {
                                                        class: "settings-row",
                                                        div {
                                                            div { style: "font-size:11px;color:var(--text-muted);", {if vi { "Tên hiển thị" } else { "Display Name" }} }
                                                            div { style: "font-size:13px;font-weight:600;margin-top:2px;", "{profile_name()}" }
                                                        }
                                                        button {
                                                            class: "settings-btn-sec",
                                                            onclick: move |_| {
                                                                settings_tab.set("appearance".to_string());
                                                                let _ = document::eval("var el=document.getElementById('settings-sec-appearance'); if(el) el.scrollIntoView({behavior:'smooth',block:'start'});");
                                                            },
                                                            {if vi { "Chỉnh sửa" } else { "Edit" }}
                                                        }
                                                    }
                                                    div {
                                                        class: "settings-row",
                                                        div {
                                                            style: "flex:1;min-width:0;",
                                                            div { style: "font-size:11px;color:var(--text-muted);", {if vi { "Tiểu sử / Trạng thái" } else { "Bio / Status" }} }
                                                            if settings_editing_bio() {
                                                                div {
                                                                    style: "display:flex;gap:8px;margin-top:6px;",
                                                                    input {
                                                                        class: "plain-input",
                                                                        style: "height:32px;",
                                                                        value: "{profile_bio()}",
                                                                        oninput: move |e| profile_bio.set(e.value()),
                                                                    }
                                                                    button {
                                                                        class: "btn-primary-cta",
                                                                        style: "padding:6px 12px;font-size:12px;",
                                                                        onclick: move |_| {
                                                                            let bi = profile_bio().trim().to_string();
                                                                            if let Some(ref db) = svc_pref_bio.db {
                                                                                let _ = db.kv_set("ferrum_prefs", "ferrum_profile_bio", &bi);
                                                                            }
                                                                            settings_editing_bio.set(false);
                                                                            status_note.set(if vi { "Đã lưu tiểu sử.".to_string() } else { "Bio saved.".to_string() });
                                                                        },
                                                                        {if vi { "Lưu" } else { "Save" }}
                                                                    }
                                                                }
                                                            } else {
                                                                div { style: "font-size:12.5px;color:var(--text-secondary);margin-top:2px;", "{profile_bio()}" }
                                                            }
                                                        }
                                                        if !settings_editing_bio() {
                                                            button {
                                                                class: "settings-btn-sec",
                                                                onclick: move |_| settings_editing_bio.set(true),
                                                                {if vi { "Chỉnh sửa" } else { "Edit" }}
                                                            }
                                                        }
                                                    }
                                                    div {
                                                        class: "settings-row",
                                                        style: "flex-direction:column;align-items:stretch;gap:8px;",
                                                        div {
                                                            style: "display:flex;align-items:center;justify-content:space-between;gap:10px;flex-wrap:wrap;",
                                                            div {
                                                                div { style: "font-size:12.5px;font-weight:600;display:flex;align-items:center;gap:6px;",
                                                                    SvgIcon { path_html: ICON_SHIELD_CHECK, size: 14 }
                                                                    span { {if vi { "Bảo mật 2 lớp (2FA Authenticator)" } else { "Two-Factor Authentication (2FA TOTP)" }} }
                                                                }
                                                                div { style: "font-size:11.5px;color:var(--text-muted);margin-top:2px;",
                                                                    {if vi { "Quét mã QR bằng Google Authenticator để bảo vệ tài khoản khi đăng nhập." } else { "Scan QR code with Google Authenticator to protect your sign-in." }}
                                                                }
                                                            }
                                                            if is_guest_session() {
                                                                span { style: "font-size:11px;color:var(--text-muted);",
                                                                    {if vi { "Đăng nhập tài khoản để bật 2FA" } else { "Sign in to enable 2FA" }}
                                                                }
                                                            } else if totp_enabled() {
                                                                div {
                                                                    style: "display:flex;align-items:center;gap:8px;",
                                                                    span { style: "font-size:11px;font-weight:700;color:var(--emerald);",
                                                                        {if vi { "Đang bật" } else { "Enabled" }}
                                                                    }
                                                                    button {
                                                                        class: "settings-btn-sec",
                                                                        style: "color:#fb7185;border-color:rgba(244,63,94,0.3);",
                                                                        onclick: move |_| {
                                                                            totp_feedback.set(String::new());
                                                                            totp_code_input.set(String::new());
                                                                            totp_setup_secret.set(Some("__DISABLE__".to_string()));
                                                                        },
                                                                        {if vi { "Tắt 2FA" } else { "Disable 2FA" }}
                                                                    }
                                                                }
                                                            } else {
                                                                button {
                                                                    class: "settings-btn-sec",
                                                                    onclick: move |_| {
                                                                        let sec = generate_totp_secret();
                                                                        totp_setup_secret.set(Some(sec));
                                                                        totp_code_input.set(String::new());
                                                                        totp_feedback.set(String::new());
                                                                    },
                                                                    {if vi { "Bật 2FA" } else { "Enable 2FA" }}
                                                                }
                                                            }
                                                        }
                                                        if !is_guest_session() {
                                                            if let Some(ref sec_val) = totp_setup_secret() {
                                                                if sec_val == "__DISABLE__" {
                                                                    div {
                                                                        class: "totp-setup-box",
                                                                        input {
                                                                            class: "plain-input",
                                                                            style: "max-width:170px;height:32px;",
                                                                            placeholder: if vi { "Nhập mã 6 số để tắt..." } else { "6-digit code to disable..." },
                                                                            value: "{totp_code_input()}",
                                                                            oninput: move |e| totp_code_input.set(e.value()),
                                                                        }
                                                                        button {
                                                                            class: "btn-primary-cta",
                                                                            style: "padding:6px 12px;font-size:12px;",
                                                                            onclick: {
                                                                                let db_t = svc.db.clone();
                                                                                move |_| {
                                                                                    let uid = active_user_id();
                                                                                    let stored = db_t.as_ref().and_then(|d| d.kv_get("ferrum_totp", &uid).ok().flatten()).unwrap_or_default();
                                                                                    if verify_totp_code(&stored, &totp_code_input(), now_millis() / 1000) {
                                                                                        if let Some(ref db) = db_t {
                                                                                            let _ = db.kv_set("ferrum_totp", &uid, "");
                                                                                        }
                                                                                        totp_enabled.set(false);
                                                                                        totp_setup_secret.set(None);
                                                                                        totp_code_input.set(String::new());
                                                                                        status_note.set(if vi { "Đã tắt bảo mật 2FA." } else { "2FA disabled." }.to_string());
                                                                                    } else {
                                                                                        totp_feedback.set(if vi { "Mã 6 số không đúng." } else { "Invalid 6-digit code." }.to_string());
                                                                                    }
                                                                                }
                                                                            },
                                                                            {if vi { "Xác nhận tắt" } else { "Confirm Disable" }}
                                                                        }
                                                                        button {
                                                                            class: "settings-btn-sec",
                                                                            onclick: move |_| totp_setup_secret.set(None),
                                                                            {if vi { "Hủy" } else { "Cancel" }}
                                                                        }
                                                                    }
                                                                } else {
                                                                    {
                                                                        let sec_save = sec_val.clone();
                                                                        let uri = build_otpauth_uri(&active_user_label(), sec_val);
                                                                        let qr_url = build_qr_image_url(&uri);
                                                                        rsx! {
                                                                            div {
                                                                                class: "totp-setup-box",
                                                                                div { class: "totp-qr-frame", img { src: "{qr_url}", alt: "2FA QR" } }
                                                                                div {
                                                                                    style: "flex:1;min-width:200px;display:flex;flex-direction:column;gap:8px;",
                                                                                    div { style: "font-size:11.5px;color:var(--text-secondary);",
                                                                                        {if vi { "1. Quét mã QR bằng Google Authenticator hoặc nhập khóa thủ công:" } else { "1. Scan QR in Google Authenticator or enter secret key:" }}
                                                                                    }
                                                                                    div { style: "font-family:ui-monospace,Consolas,monospace;font-size:12px;font-weight:700;letter-spacing:0.12em;color:var(--accent);", "{sec_val}" }
                                                                                    div {
                                                                                        style: "display:flex;gap:8px;align-items:center;flex-wrap:wrap;",
                                                                                        input {
                                                                                            class: "plain-input",
                                                                                            style: "max-width:155px;height:32px;",
                                                                                            placeholder: if vi { "Mã 6 số..." } else { "6-digit code..." },
                                                                                            value: "{totp_code_input()}",
                                                                                            oninput: move |e| totp_code_input.set(e.value()),
                                                                                        }
                                                                                        button {
                                                                                            class: "btn-primary-cta",
                                                                                            style: "padding:6px 12px;font-size:12px;",
                                                                                            onclick: {
                                                                                                let db_s = svc.db.clone();
                                                                                                move |_| {
                                                                                                    if verify_totp_code(&sec_save, &totp_code_input(), now_millis() / 1000) {
                                                                                                        if let Some(ref db) = db_s {
                                                                                                            let _ = db.kv_set("ferrum_totp", &active_user_id(), &sec_save);
                                                                                                        }
                                                                                                        totp_enabled.set(true);
                                                                                                        totp_setup_secret.set(None);
                                                                                                        totp_code_input.set(String::new());
                                                                                                        totp_feedback.set(String::new());
                                                                                                        status_note.set(if vi { "Đã kích hoạt bảo mật 2FA!" } else { "2FA enabled!" }.to_string());
                                                                                                    } else {
                                                                                                        totp_feedback.set(if vi { "Mã 6 số không khớp, thử lại." } else { "Code mismatch, try again." }.to_string());
                                                                                                    }
                                                                                                }
                                                                                            },
                                                                                            {if vi { "Xác nhận kích hoạt" } else { "Verify & Enable" }}
                                                                                        }
                                                                                        button {
                                                                                            class: "settings-btn-sec",
                                                                                            onclick: move |_| totp_setup_secret.set(None),
                                                                                            {if vi { "Hủy" } else { "Cancel" }}
                                                                                        }
                                                                                    }
                                                                                }
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                                if !totp_feedback().is_empty() {
                                                                    div { style: "font-size:11.5px;color:#fb7185;", "{totp_feedback()}" }
                                                                }
                                                            }
                                                        }
                                                    }
                                                    div {
                                                        class: "settings-row",
                                                        div {
                                                            div { style: "font-size:11px;color:var(--text-muted);", {if vi { "Thiết bị đang đăng nhập" } else { "Signed-in Device" }} }
                                                            div { style: "font-size:12.5px;margin-top:2px;", "Spytify Ferrum Native Windows Desktop" }
                                                        }
                                                        span { style: "font-size:11px;color:var(--emerald);font-weight:600;display:flex;align-items:center;gap:6px;",
                                                            span { class: "emerald-dot" }
                                                            span { {if vi { "Đang hoạt động" } else { "Current Device" }} }
                                                        }
                                                    }
                                                }
                                            }

                                            section {
                                                id: "settings-sec-appearance",
                                                class: "settings-section",
                                                div {
                                                    h2 { class: "settings-section-title", {if vi { "Hồ sơ & Giao diện" } else { "Profile & Appearance" }} }
                                                    p { class: "settings-section-sub", {if vi { "Tuỳ chỉnh tên hiển thị, Avatar Đặc vụ, chế độ sáng/tối và bảng màu Spy Themes." } else { "Customize your display name, Agent avatar presets, theme mode, and accent color." }} }
                                                }

                                                div {
                                                    class: "settings-panel",
                                                    div {
                                                        class: "settings-row",
                                                        style: "flex-direction:column;align-items:stretch;gap:10px;",
                                                        div {
                                                            div { style: "font-size:12px;font-weight:600;", {if vi { "Tên hiển thị (Spy Jam & Hồ sơ)" } else { "Display Name (Spy Jam & Profile)" }} }
                                                            div { style: "font-size:11px;color:var(--text-muted);margin-top:2px;", "{active_user_label()}" }
                                                        }
                                                        div {
                                                            style: "display:flex;gap:8px;",
                                                            input {
                                                                class: "plain-input",
                                                                placeholder: if vi { "Nhập tên hiển thị..." } else { "Enter display name..." },
                                                                value: "{profile_name()}",
                                                                oninput: move |e| profile_name.set(e.value()),
                                                            }
                                                            button {
                                                                class: "btn-primary-cta",
                                                                style: "padding:7px 16px;font-size:12px;",
                                                                onclick: move |_| {
                                                                    let nm = profile_name().trim().to_string();
                                                                    let bi = profile_bio().trim().to_string();
                                                                    if let Some(ref db) = svc_pref_prof.db {
                                                                        if !nm.is_empty() {
                                                                            let _ = db.kv_set("ferrum_prefs", "ferrum_profile_name", &nm);
                                                                        }
                                                                        let _ = db.kv_set("ferrum_prefs", "ferrum_profile_bio", &bi);
                                                                    }
                                                                    status_note.set(if vi { "Đã lưu tên hiển thị.".to_string() } else { "Display name saved.".to_string() });
                                                                },
                                                                SvgIcon { path_html: ICON_CHECK, size: 13 }
                                                                span { {if vi { "Lưu tên hiển thị" } else { "Save Name" }} }
                                                            }
                                                        }
                                                    }
                                                }

                                                div {
                                                    class: "settings-panel",
                                                    div {
                                                        class: "settings-row",
                                                        style: "flex-direction:column;align-items:stretch;gap:12px;",
                                                        div {
                                                            style: "display:flex;align-items:center;justify-content:space-between;",
                                                            span { style: "font-size:12px;font-weight:600;", {if vi { "Avatar Đặc vụ Spytify" } else { "Spy Agent Avatars" }} }
                                                            if svc.has_avatar {
                                                                button {
                                                                    class: "settings-btn-sec",
                                                                    onclick: {
                                                                        let db_c = svc_pref_av.db.clone();
                                                                        move |_| {
                                                                            avatar_preset.set(String::new());
                                                                            if let Some(ref db) = db_c {
                                                                                let _ = db.kv_set("ferrum_prefs", "ferrum_profile_avatar_preset", "");
                                                                            }
                                                                        }
                                                                    },
                                                                    {if vi { "Dùng ảnh gốc tài khoản" } else { "Use Original Avatar" }}
                                                                }
                                                            }
                                                        }
                                                        div {
                                                            class: "settings-avatar-grid",
                                                            for (aid, alabel, aurl) in SPY_PRESET_AVATARS {
                                                                {
                                                                    let is_sel = avatar_preset() == *aid;
                                                                    let aid_s = (*aid).to_string();
                                                                    let db_c = svc_pref_av.db.clone();
                                                                    rsx! {
                                                                        button {
                                                                            key: "{aid}",
                                                                            class: if is_sel { "settings-avatar-card active" } else { "settings-avatar-card" },
                                                                            title: "{alabel}",
                                                                            onclick: move |_| {
                                                                                avatar_preset.set(aid_s.clone());
                                                                                if let Some(ref db) = db_c {
                                                                                    let _ = db.kv_set("ferrum_prefs", "ferrum_profile_avatar_preset", &aid_s);
                                                                                }
                                                                            },
                                                                            img { src: "{aurl}" }
                                                                            span { "{alabel}" }
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }

                                                div {
                                                    class: "settings-panel",
                                                    div {
                                                        class: "settings-row",
                                                        style: "flex-direction:column;align-items:stretch;gap:14px;",
                                                        div {
                                                            span { style: "font-size:12px;font-weight:600;display:block;margin-bottom:10px;", {if vi { "Chế độ hiển thị (Theme Mode)" } else { "Theme Mode" }} }
                                                            div {
                                                                class: "settings-mode-grid",
                                                                button {
                                                                    class: "settings-mode-card",
                                                                    style: if theme_mode() == "dark" { "background:#09090b;border-color:rgba(255,255,255,0.4);" } else { "background:#09090b;opacity:0.75;" },
                                                                    onclick: {
                                                                        let db_c = svc_pref_theme.db.clone();
                                                                        move |_| {
                                                                            theme_mode.set("dark".to_string());
                                                                            if let Some(ref db) = db_c {
                                                                                let _ = db.kv_set("ferrum_prefs", "theme_mode", "dark");
                                                                            }
                                                                        }
                                                                    },
                                                                    div {
                                                                        style: "display:flex;align-items:center;gap:10px;min-width:0;",
                                                                        div { style: "width:34px;height:34px;border-radius:8px;background:#161620;border:1px solid rgba(255,255,255,0.1);display:flex;align-items:center;justify-content:center;color:#e4e4e7;flex-shrink:0;",
                                                                            SvgIcon { path_html: ICON_MOON, size: 15 }
                                                                        }
                                                                        div {
                                                                            div { style: "font-size:12px;font-weight:600;color:#fff;", {if vi { "Tối (Dark Stealth)" } else { "Dark Stealth" }} }
                                                                            div { style: "font-size:11px;color:#a1a1aa;", "Obsidian OLED" }
                                                                        }
                                                                    }
                                                                    if theme_mode() == "dark" {
                                                                        span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_CHECK, size: 15 } }
                                                                    }
                                                                }
                                                                button {
                                                                    class: "settings-mode-card",
                                                                    style: if theme_mode() == "light" { "background:#f4f2ec;border-color:#1f242d;" } else { "background:#f4f2ec;opacity:0.9;" },
                                                                    onclick: {
                                                                        let db_c = svc_pref_theme.db.clone();
                                                                        move |_| {
                                                                            theme_mode.set("light".to_string());
                                                                            if let Some(ref db) = db_c {
                                                                                let _ = db.kv_set("ferrum_prefs", "theme_mode", "light");
                                                                            }
                                                                        }
                                                                    },
                                                                    div {
                                                                        style: "display:flex;align-items:center;gap:10px;min-width:0;",
                                                                        div { style: "width:34px;height:34px;border-radius:8px;background:#fef3c7;border:1px solid #fde68a;display:flex;align-items:center;justify-content:center;color:#f59e0b;flex-shrink:0;",
                                                                            SvgIcon { path_html: ICON_SUN, size: 15 }
                                                                        }
                                                                        div {
                                                                            div { style: "font-size:12px;font-weight:600;color:#0f172a;", {if vi { "Sáng (Light Dossier)" } else { "Light Dossier" }} }
                                                                            div { style: "font-size:11px;color:#64748b;", "Clean Slate" }
                                                                        }
                                                                    }
                                                                    if theme_mode() == "light" {
                                                                        span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_CHECK, size: 15 } }
                                                                    }
                                                                }
                                                            }
                                                        }

                                                        div {
                                                            style: "border-top:1px solid rgba(255,255,255,0.06);padding-top:14px;",
                                                            span { style: "font-size:12px;font-weight:600;display:block;margin-bottom:10px;", {if vi { "Màu chủ đạo (8 Spy Themes)" } else { "Accent Color (8 Spy Themes)" }} }
                                                            div {
                                                                class: "settings-theme-grid",
                                                                for (hex, label) in THEME_PALETTE {
                                                                    {
                                                                        let is_on = accent_color().eq_ignore_ascii_case(hex);
                                                                        let hex_s = (*hex).to_string();
                                                                        let db_c = svc_pref_accent.db.clone();
                                                                        rsx! {
                                                                            button {
                                                                                key: "{hex}",
                                                                                class: if is_on { "settings-theme-card active" } else { "settings-theme-card" },
                                                                                onclick: move |_| {
                                                                                    accent_color.set(hex_s.clone());
                                                                                    if let Some(ref db) = db_c {
                                                                                        let _ = db.kv_set("ferrum_prefs", "accent_color", &hex_s);
                                                                                    }
                                                                                },
                                                                                div {
                                                                                    style: "width:22px;height:22px;border-radius:6px;background:{hex};border:1px solid rgba(255,255,255,0.14);flex-shrink:0;display:flex;align-items:center;justify-content:center;color:#09090b;",
                                                                                    if is_on {
                                                                                        SvgIcon { path_html: ICON_CHECK, size: 12 }
                                                                                    }
                                                                                }
                                                                                div {
                                                                                    style: "min-width:0;",
                                                                                    div { style: "font-size:11.5px;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "{label}" }
                                                                                    div { style: "font-size:10px;color:var(--text-muted);font-variant-numeric:tabular-nums;", "{hex}" }
                                                                                }
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                            div {
                                                                style: "margin-top:12px;padding:10px 12px;border-radius:10px;background:rgba(255,255,255,0.03);border:1px solid rgba(255,255,255,0.06);display:flex;align-items:center;gap:12px;",
                                                                input {
                                                                    r#type: "color",
                                                                    value: "{accent_color()}",
                                                                    style: "width:28px;height:28px;border:none;background:transparent;cursor:pointer;",
                                                                    oninput: {
                                                                        let db_c = svc_pref_accent.db.clone();
                                                                        move |e: FormEvent| {
                                                                            let val = e.value();
                                                                            accent_color.set(val.clone());
                                                                            if let Some(ref db) = db_c {
                                                                                let _ = db.kv_set("ferrum_prefs", "accent_color", &val);
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                                div {
                                                                    style: "flex:1;min-width:0;",
                                                                    div { style: "font-size:12px;font-weight:600;", {if vi { "Màu Hex tuỳ chỉnh" } else { "Custom Accent Hex" }} }
                                                                    div { style: "font-size:11px;color:var(--text-muted);", {if vi { "Chọn bất kỳ sắc thái nào cho giao diện." } else { "Pick any custom accent shade." }} }
                                                                }
                                                                span { style: "font-size:11px;font-variant-numeric:tabular-nums;padding:3px 8px;border-radius:6px;background:rgba(255,255,255,0.05);border:1px solid rgba(255,255,255,0.08);", "{accent_color().to_uppercase()}" }
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            section {
                                                id: "settings-sec-status",
                                                class: "settings-section",
                                                div {
                                                    h2 { class: "settings-section-title", {if vi { "Trạng thái tài khoản" } else { "Account Status" }} }
                                                    p { class: "settings-section-sub", {if vi { "Thông tin kho dữ liệu SQLite cục bộ và tình trạng tài khoản Spytify." } else { "Local SQLite database status and Spytify account health." }} }
                                                }
                                                div {
                                                    class: "settings-panel",
                                                    div {
                                                        class: "settings-row",
                                                        div {
                                                            div { style: "font-size:12.5px;font-weight:600;", {if vi { "Tình trạng tài khoản" } else { "Account Standing" }} }
                                                            div { style: "font-size:11.5px;color:var(--text-muted);margin-top:2px;", {if vi { "Không có giới hạn tính năng nào." } else { "All features active and unrestricted." }} }
                                                        }
                                                        span { style: "font-size:12px;font-weight:600;color:var(--emerald);", {if vi { "Khoẻ mạnh" } else { "Healthy" }} }
                                                    }
                                                    div {
                                                        class: "settings-row",
                                                        div {
                                                            div { style: "font-size:12.5px;font-weight:600;", {if vi { "Cơ sở dữ liệu SQLite nội bộ" } else { "Local SQLite Storage" }} }
                                                            div { style: "font-size:11.5px;color:var(--text-muted);margin-top:2px;", "{favorites().len()} bài yêu thích • {albums().len()} Album • {hist_snap.len()} lịch sử" }
                                                        }
                                                        span { style: "font-size:12px;font-weight:600;color:var(--accent);", {if vi { "Đang hoạt động" } else { "Active" }} }
                                                    }
                                                }
                                            }

                                            section {
                                                id: "settings-sec-playback",
                                                class: "settings-section",
                                                div {
                                                    h2 { class: "settings-section-title", {if vi { "Phát nhạc & Âm thanh" } else { "Playback & Audio" }} }
                                                    p { class: "settings-section-sub", {if vi { "Điều chỉnh âm lượng phát chính, chuyển bài mượt (Crossfade) và Equalizer 10 băng tần." } else { "Configure master volume, crossfade duration, and 10-band Equalizer FX." }} }
                                                }
                                                div {
                                                    class: "settings-panel",
                                                    div {
                                                        class: "settings-row",
                                                        style: "flex-direction:column;align-items:stretch;gap:10px;",
                                                        div {
                                                            style: "display:flex;align-items:center;justify-content:space-between;",
                                                            span { style: "font-size:12px;font-weight:600;", {if vi { "Âm lượng phát nhạc chính (Master)" } else { "Master Playback Volume" }} }
                                                            span { style: "font-size:12px;font-variant-numeric:tabular-nums;font-weight:600;", "{vol_now_pct}%" }
                                                        }
                                                        div {
                                                            class: "range-layer",
                                                            div { class: "range-track", div { class: "range-fill", style: "width:{vol_pct}%;" } }
                                                            div { class: "range-thumb", style: "left:{vol_pct}%;" }
                                                            input {
                                                                r#type: "range",
                                                                class: "range-input-overlay",
                                                                min: "0",
                                                                max: "100",
                                                                value: "{vol_pct}",
                                                                oninput: move |e| {
                                                                    if let Ok(v) = e.value().parse::<f32>() {
                                                                        apply_vol_settings(v / 100.0);
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                    div {
                                                        class: "settings-row",
                                                        style: "flex-direction:column;align-items:stretch;gap:10px;",
                                                        div {
                                                            style: "display:flex;align-items:center;justify-content:space-between;",
                                                            div {
                                                                div { style: "font-size:12px;font-weight:600;", "Crossfade" }
                                                                div { style: "font-size:11px;color:var(--text-muted);margin-top:2px;", {if vi { "Làm mượt đoạn chuyển tiếp giữa hai bài hát." } else { "Blend tracks seamlessly during transitions." }} }
                                                            }
                                                            span { style: "font-size:11px;font-variant-numeric:tabular-nums;padding:3px 8px;border-radius:6px;background:rgba(255,255,255,0.05);border:1px solid rgba(255,255,255,0.08);",
                                                                {if cf_now == 0 { if vi { "Tắt".to_string() } else { "Off".to_string() } } else { format!("{cf_now}s") }}
                                                            }
                                                        }
                                                        div {
                                                            style: "display:grid;grid-template-columns:repeat(5,1fr);gap:6px;",
                                                            for sec in [0u8, 3, 5, 8, 12] {
                                                                {
                                                                    let is_cf = cf_now == sec;
                                                                    let db_c = svc_pref_cf.db.clone();
                                                                    let lbl = if sec == 0 { if vi { "Tắt".to_string() } else { "Off".to_string() } } else { format!("{sec}s") };
                                                                    rsx! {
                                                                        button {
                                                                            key: "cf_{sec}",
                                                                            class: if is_cf { "btn-primary-cta" } else { "settings-btn-sec" },
                                                                            style: "width:100%;justify-content:center;padding:7px 8px;border-radius:8px;",
                                                                            onclick: move |_| {
                                                                                crossfade_secs.set(sec);
                                                                                if let Some(ref db) = db_c {
                                                                                    let _ = db.kv_set("ferrum_prefs", "ferrum_crossfade", &sec.to_string());
                                                                                }
                                                                            },
                                                                            "{lbl}"
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                    div {
                                                        class: "settings-row",
                                                        div {
                                                            div { style: "font-size:12px;font-weight:600;", {if vi { "Bộ chỉnh âm 10 băng tần (Equalizer FX)" } else { "10-Band Equalizer & Speed FX" }} }
                                                            div { style: "font-size:11px;color:var(--text-muted);margin-top:2px;", {if vi { "Điều chỉnh Bass, Mid, Treble và Slowed / Nightcore." } else { "Adjust Bass, Mid, Treble, and playback speed presets." }} }
                                                        }
                                                        button {
                                                            class: "settings-btn-sec",
                                                            onclick: move |_| show_eq_modal.set(true),
                                                            SvgIcon { path_html: ICON_SLIDERS, size: 13 }
                                                            span { {if vi { "Mở Equalizer" } else { "Open Equalizer" }} }
                                                        }
                                                    }
                                                }
                                            }

                                            section {
                                                id: "settings-sec-storage",
                                                class: "settings-section",
                                                div {
                                                    h2 { class: "settings-section-title", {if vi { "Tải xuống & Lưu trữ" } else { "Downloads & Storage" }} }
                                                    p { class: "settings-section-sub", {if vi { "Quản lý thư mục nhạc cục bộ và bộ nhớ đệm nhị phân AppData (tối đa 64 MB)." } else { "Manage local music folder and AppData binary media disk cache." }} }
                                                }
                                                div {
                                                    class: "settings-panel",
                                                    div {
                                                        class: "settings-row",
                                                        div {
                                                            div { style: "font-size:12.5px;font-weight:600;", {if vi { "Cache nhị phân AppData (Ferrum)" } else { "AppData Binary Disk Cache" }} }
                                                            div { style: "font-size:11.5px;color:var(--text-muted);margin-top:2px;", "{stats_snap.file_count} ảnh ({stats_snap.cover_count} bìa, {stats_snap.avatar_count} avatar) • {format_bytes(stats_snap.total_bytes)} / 64 MB" }
                                                        }
                                                        button {
                                                            class: "settings-btn-sec",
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
                                                    div {
                                                        class: "settings-row",
                                                        div {
                                                            div { style: "font-size:12.5px;font-weight:600;", {if vi { "Thư mục nhạc máy tính & Tải xuống" } else { "Local Music & Downloads Folder" }} }
                                                            div { style: "font-size:11.5px;font-variant-numeric:tabular-nums;color:var(--text-muted);margin-top:2px;", "{local_folder_input()}" }
                                                        }
                                                        div {
                                                            style: "display:flex;gap:8px;flex-wrap:wrap;",
                                                            button {
                                                                class: "settings-btn-sec",
                                                                onclick: {
                                                                    let db_st = svc.db.clone();
                                                                    move |_| {
                                                                        let cur_dir = local_folder_input().trim().to_string();
                                                                        let db_save = db_st.clone();
                                                                        spawn(async move {
                                                                            if let Ok(Some(picked)) = tokio::task::spawn_blocking(move || {
                                                                                pick_folder_native(if cur_dir.is_empty() { None } else { Some(cur_dir.as_str()) })
                                                                            })
                                                                            .await
                                                                            {
                                                                                local_folder_input.set(picked.clone());
                                                                                if let Some(ref db) = db_save {
                                                                                    let _ = db.kv_set("ferrum_prefs", "local_dir", &picked);
                                                                                }
                                                                                let p = PathBuf::from(picked);
                                                                                if let Ok(found) = tokio::task::spawn_blocking(move || scan_local_audio_dir(&p)).await {
                                                                                    status_note.set(format!("Đã quét {} bài hát từ thư mục vừa chọn", found.len()));
                                                                                    local_tracks.set(found);
                                                                                }
                                                                            }
                                                                        });
                                                                    }
                                                                },
                                                                SvgIcon { path_html: ICON_FOLDER_OPEN, size: 13 }
                                                                span { {if vi { "Chọn thư mục" } else { "Browse" }} }
                                                            }
                                                            button {
                                                                class: "settings-btn-sec",
                                                                onclick: move |_| {
                                                                    if let Err(e) = open_folder_in_explorer(&local_folder_input()) {
                                                                        status_note.set(e);
                                                                    }
                                                                },
                                                                SvgIcon { path_html: ICON_EXTERNAL_LINK, size: 13 }
                                                                span { {if vi { "Mở thư mục" } else { "Open" }} }
                                                            }
                                                            button {
                                                                class: "settings-btn-sec",
                                                                onclick: move |_| nav_local_btn(AppView::Local),
                                                                {if vi { "Thư viện" } else { "Library" }}
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            section {
                                                id: "settings-sec-cloud",
                                                class: "settings-section",
                                                div {
                                                    h2 { class: "settings-section-title", {if vi { "Đồng bộ & Sao lưu" } else { "Cloud Sync & Backup" }} }
                                                    p { class: "settings-section-sub", {if vi { "Đồng bộ hai chiều hồ sơ, bài hát yêu thích, album và lịch sử nghe Spytify." } else { "Two-way cloud sync for your Spytify profile, favorites, albums, and history." }} }
                                                }
                                                div {
                                                    class: "settings-panel",
                                                    div {
                                                        class: "settings-row",
                                                        div {
                                                            div { style: "font-size:12.5px;font-weight:600;", {if vi { "Đồng bộ đám mây Spytify" } else { "Spytify Cloud Sync" }} }
                                                            div { style: "font-size:11.5px;color:var(--text-muted);margin-top:2px;",
                                                                {if !cloud_sync_msg().is_empty() {
                                                                    cloud_sync_msg()
                                                                } else if vi {
                                                                    "Tự động đồng bộ hồ sơ, danh sách phát và Spy Jam".to_string()
                                                                } else {
                                                                    "Sync your profile, playlists, and Spy Jam".to_string()
                                                                }}
                                                            }
                                                        }
                                                        span {
                                                            style: if is_live_cloud { "font-size:11px;font-weight:600;color:var(--emerald);padding:4px 10px;border-radius:999px;background:rgba(52,211,153,0.12);" } else { "font-size:11px;color:var(--text-muted);" },
                                                            {if is_live_cloud { if vi { "Sẵn sàng" } else { "Ready" } } else { if vi { "Chưa kết nối" } else { "Disconnected" } }}
                                                        }
                                                    }
                                                    div {
                                                        class: "settings-row",
                                                        div {
                                                            div { style: "font-size:12px;font-weight:600;", {if vi { "Đồng bộ dữ liệu tài khoản" } else { "Account Data Sync" }} }
                                                            div { style: "font-size:11px;color:var(--text-muted);margin-top:2px;", {if is_guest_session() { if vi { "Cần đăng nhập tài khoản để đồng bộ.".to_string() } else { "Sign in to enable cloud sync.".to_string() } } else { active_user_label() }} }
                                                        }
                                                        div {
                                                            style: "display:flex;gap:8px;",
                                                            button {
                                                                class: "settings-btn-sec",
                                                                disabled: cloud_sync_busy() || is_guest_session() || !is_live_cloud,
                                                                onclick: {
                                                                    let svc_pu = svc.clone();
                                                                    move |_| {
                                                                        let cfg = svc_pu.cloud_cfg.clone();
                                                                        let db_c = svc_pu.db.clone();
                                                                        let uid = active_user_id();
                                                                        cloud_sync_busy.set(true);
                                                                        cloud_sync_msg.set(if vi { "Đang tải từ đám mây...".to_string() } else { "Pulling from cloud...".to_string() });
                                                                        spawn(async move {
                                                                            match cloud_sync_pull(cfg, &uid).await {
                                                                                Ok(bundle) => {
                                                                                    if let Some(dn) = bundle.display_name { profile_name.set(dn); }
                                                                                    if let Some(bi) = bundle.bio { profile_bio.set(bi); }
                                                                                    if let Some(ac) = bundle.accent_color { accent_color.set(ac); }
                                                                                    if let Some(tm) = bundle.theme_mode { theme_mode.set(tm); }
                                                                                    {
                                                                                        let deleted_ids = load_deleted_album_ids(&db_c, &uid);
                                                                                        let mapped: Vec<FerrumAlbum> = bundle
                                                                                            .albums
                                                                                            .into_iter()
                                                                                            .map(|(id, title, tracks)| FerrumAlbum {
                                                                                                id,
                                                                                                title,
                                                                                                tracks,
                                                                                                cover_art: None,
                                                                                                description: None,
                                                                                            })
                                                                                            .collect();
                                                                                        let merged = merge_cloud_albums_respecting_tombstones(
                                                                                            albums(),
                                                                                            mapped,
                                                                                            &deleted_ids,
                                                                                            |a| a.id.as_str(),
                                                                                        );
                                                                                        persist_albums(&db_c, &uid, &merged);
                                                                                        albums.set(merged);
                                                                                    }
                                                                                    if !bundle.favorites.is_empty() {
                                                                                        let mut ids = HashSet::new();
                                                                                        for tr in &bundle.favorites {
                                                                                            ids.insert(tr.id.clone());
                                                                                            if let Some(ref db) = db_c {
                                                                                                let _ = db.toggle_favorite(&uid, tr);
                                                                                            }
                                                                                        }
                                                                                        favorite_ids.set(ids);
                                                                                        favorites.set(bundle.favorites);
                                                                                    }
                                                                                    if !bundle.history.is_empty() {
                                                                                        history_tracks.set(bundle.history);
                                                                                    }
                                                                                    cloud_sync_msg.set(if vi { "Đã tải đồng bộ thành công!".to_string() } else { "Cloud pull complete!".to_string() });
                                                                                }
                                                                                Err(e) => cloud_sync_msg.set(e),
                                                                            }
                                                                            cloud_sync_busy.set(false);
                                                                        });
                                                                    }
                                                                },
                                                                {if vi { "Tải từ Đám mây" } else { "Pull Cloud" }}
                                                            }
                                                            button {
                                                                class: "btn-primary-cta",
                                                                style: "padding:6px 12px;font-size:11.5px;",
                                                                disabled: cloud_sync_busy() || is_guest_session() || !is_live_cloud,
                                                                onclick: {
                                                                    let svc_ps = svc.clone();
                                                                    move |_| {
                                                                        let cfg = svc_ps.cloud_cfg.clone();
                                                                        let uid = active_user_id();
                                                                        let uname = active_username();
                                                                        let dname = profile_name();
                                                                        let bio = profile_bio();
                                                                        let acc = accent_color();
                                                                        let thm = theme_mode();
                                                                        let albs: Vec<(String, String, Vec<Track>)> = albums().into_iter().map(|a| (a.id, a.title, a.tracks)).collect();
                                                                        let favs = favorites();
                                                                        let hist = history_tracks();
                                                                        cloud_sync_busy.set(true);
                                                                        cloud_sync_msg.set(if vi { "Đang đẩy dữ liệu lên đám mây...".to_string() } else { "Pushing to cloud...".to_string() });
                                                                        spawn(async move {
                                                                            match cloud_sync_push(cfg, &uid, &uname, &dname, &bio, &acc, &thm, &albs, &favs, &hist).await {
                                                                                Ok(cnt) => cloud_sync_msg.set(format!("Đã đồng bộ {cnt} mục lên đám mây!")),
                                                                                Err(e) => cloud_sync_msg.set(e),
                                                                            }
                                                                            cloud_sync_busy.set(false);
                                                                        });
                                                                    }
                                                                },
                                                                SvgIcon { path_html: ICON_CLOUD, size: 13 }
                                                                span { {if vi { "Đồng bộ ngay" } else { "Push Sync" }} }
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            section {
                                                id: "settings-sec-system",
                                                class: "settings-section",
                                                div {
                                                    h2 { class: "settings-section-title", {if vi { "Hệ thống & Desktop" } else { "System & Desktop" }} }
                                                    p { class: "settings-section-sub", {if vi { "Khay hệ thống, phím Media toàn cục, Mini Player và Spytify Remote." } else { "System tray, global media keys, Mini Player, and Spytify Remote." }} }
                                                }
                                                div {
                                                    class: "settings-panel",
                                                    div {
                                                        class: "settings-row",
                                                        div {
                                                            div { style: "font-size:12.5px;font-weight:600;", {if vi { "Thu xuống khay hệ thống khi bấm X" } else { "Close to System Tray" }} }
                                                            div { style: "font-size:11.5px;color:var(--text-muted);margin-top:2px;", {if vi { "Giữ nhạc tiếp tục phát nền trong khay đồng hồ Windows." } else { "Keep music playing silently in the Windows tray." }} }
                                                        }
                                                        button {
                                                            class: if close_to_tray() { "toggle-switch on" } else { "toggle-switch" },
                                                            onclick: {
                                                                let db_t = svc.db.clone();
                                                                move |_| {
                                                                    let next = !close_to_tray();
                                                                    close_to_tray.set(next);
                                                                    if let Some(ref db) = db_t {
                                                                        let _ = db.kv_set("ferrum_prefs", "close_to_tray", if next { "true" } else { "false" });
                                                                    }
                                                                }
                                                            },
                                                            span { class: "toggle-switch-knob" }
                                                        }
                                                    }
                                                    div {
                                                        class: "settings-row",
                                                        div {
                                                            div { style: "font-size:12.5px;font-weight:600;display:flex;align-items:center;gap:6px;",
                                                                SvgIcon { path_html: ICON_KEYBOARD, size: 14 }
                                                                span { {if vi { "Phím Media toàn cục (Global Media Keys)" } else { "Global Hardware Media Keys" }} }
                                                            }
                                                            div { style: "font-size:11.5px;color:var(--text-muted);margin-top:2px;", "Play/Pause • Next Track • Previous Track" }
                                                        }
                                                        span { style: "font-size:11px;font-weight:600;color:var(--emerald);", {if vi { "Đang bật" } else { "Active" }} }
                                                    }
                                                    div {
                                                        class: "settings-row",
                                                        div {
                                                            div { style: "font-size:12.5px;font-weight:600;display:flex;align-items:center;gap:6px;",
                                                                SvgIcon { path_html: ICON_SMARTPHONE, size: 14 }
                                                                span { "Spytify Remote & Mini Player" }
                                                            }
                                                            div { style: "font-size:11.5px;color:var(--text-muted);margin-top:2px;", {if vi { "Điều khiển từ điện thoại hoặc thu gọn cửa sổ Mini Always-on-Top." } else { "Control playback from mobile or launch Always-on-Top Mini Player." }} }
                                                        }
                                                        div {
                                                            style: "display:flex;gap:8px;",
                                                            button {
                                                                class: "settings-btn-sec",
                                                                onclick: move |_| show_remote_modal.set(true),
                                                                "Remote"
                                                            }
                                                            button {
                                                                class: "settings-btn-sec",
                                                                onclick: {
                                                                    let mut sw_m_set = switch_window_mode.clone();
                                                                    move |_| sw_m_set(WindowMode::Mini)
                                                                },
                                                                "Mini Player"
                                                            }
                                                        }
                                                    }
                                                    div {
                                                        class: "settings-row",
                                                        div {
                                                            div { style: "font-size:12.5px;font-weight:600;", "Spytify Ferrum Desktop v{CURRENT_FERRUM_VERSION}" }
                                                            div { style: "font-size:11.5px;color:var(--text-muted);margin-top:2px;",
                                                                {if !update_status_msg().is_empty() { update_status_msg() } else { "Dioxus 0.6 + WebView2 + Rodio + Tokio".to_string() }}
                                                            }
                                                        }
                                                        div {
                                                            style: "display:flex;gap:8px;flex-wrap:wrap;",
                                                            button {
                                                                class: "settings-btn-sec",
                                                                disabled: update_checking(),
                                                                onclick: move |_| {
                                                                    update_checking.set(true);
                                                                    update_status_msg.set(if vi { "Đang kiểm tra GitHub Releases...".to_string() } else { "Checking GitHub Releases...".to_string() });
                                                                    spawn(async move {
                                                                        match check_github_update().await {
                                                                            Ok(outcome) => {
                                                                                if outcome.has_update {
                                                                                    if let Some(info) = outcome.info {
                                                                                        update_status_msg.set(format!("Có bản mới: {}", info.version));
                                                                                        update_modal_info.set(Some(info));
                                                                                        show_update_modal.set(true);
                                                                                    }
                                                                                } else {
                                                                                    update_status_msg.set(if vi {
                                                                                        format!("Bạn đang dùng phiên bản mới nhất (v{}).", outcome.current_version)
                                                                                    } else {
                                                                                        format!("Up to date (v{}).", outcome.current_version)
                                                                                    });
                                                                                }
                                                                            }
                                                                            Err(e) => update_status_msg.set(e),
                                                                        }
                                                                        update_checking.set(false);
                                                                    });
                                                                },
                                                                SvgIcon { path_html: ICON_REFRESH, size: 13 }
                                                                span { {if update_checking() { if vi { "Đang kiểm tra..." } else { "Checking..." } } else { if vi { "Kiểm tra cập nhật" } else { "Check Updates" } }} }
                                                            }
                                                             button {
                                                                class: "settings-btn-sec",
                                                                onclick: move |_| show_whats_new.set(true),
                                                                SvgIcon { path_html: ICON_SPARKLES, size: 13 }
                                                                span { {if vi { "Có gì mới" } else { "What's New" }} }
                                                            }
                                                        }
                                                    }
                                                    div {
                                                        class: "settings-row",
                                                        style: "flex-wrap:wrap;gap:10px;",
                                                        div {
                                                            div { style: "font-size:12.5px;font-weight:600;display:flex;align-items:center;gap:6px;",
                                                                SvgIcon { path_html: ICON_COMPASS, size: 14 }
                                                                span { {if vi { "Hướng dẫn sử dụng tương tác" } else { "Interactive Walkthrough" }} }
                                                            }
                                                            div { style: "font-size:11.5px;color:var(--text-muted);margin-top:2px;",
                                                                {if vi { "Mở lại hướng dẫn 12 bước hoặc nhảy thẳng tới Spy Jam." } else { "Replay the 12-step tour or jump directly to Spy Jam." }}
                                                            }
                                                        }
                                                        div {
                                                            style: "display:flex;align-items:center;gap:8px;flex-wrap:wrap;",
                                                            button {
                                                                class: "settings-btn-sec",
                                                                onclick: {
                                                                    let mut gt_set = go_to_tour_step.clone();
                                                                    move |_| gt_set(0)
                                                                },
                                                                SvgIcon { path_html: ICON_COMPASS, size: 13 }
                                                                span { {if vi { "Mở hướng dẫn" } else { "Open Tour" }} }
                                                            }
                                                            button {
                                                                class: "settings-btn-sec",
                                                                onclick: {
                                                                    let mut gt_sj = go_to_tour_step.clone();
                                                                    move |_| gt_sj(9)
                                                                },
                                                                SvgIcon { path_html: ICON_RADIO, size: 13 }
                                                                span { {if vi { "Hướng dẫn Spy Jam" } else { "Spy Jam Tour" }} }
                                                            }
                                                            div {
                                                                style: "display:flex;align-items:center;gap:6px;margin-left:4px;",
                                                                span { style: "font-size:11.5px;color:var(--text-secondary);", {if vi { "Hiện khi mở app" } else { "Show on startup" }} }
                                                                button {
                                                                    class: if tour_auto_show() { "toggle-switch on" } else { "toggle-switch" },
                                                                    onclick: {
                                                                        let db_tour_pref = svc.db.clone();
                                                                        move |_| {
                                                                            let next = !tour_auto_show();
                                                                            tour_auto_show.set(next);
                                                                            if let Some(ref db) = db_tour_pref {
                                                                                let _ = db.kv_set("ferrum_prefs", "onboarding_auto_show", if next { "true" } else { "false" });
                                                                            }
                                                                        }
                                                                    },
                                                                    span { class: "toggle-switch-knob" }
                                                                }
                                                            }
                                                        }
                                                    }
                                                    div {
                                                        class: "settings-row",
                                                        style: "flex-direction:column;align-items:stretch;gap:10px;",
                                                        div { style: "font-size:12.5px;font-weight:600;display:flex;align-items:center;gap:6px;",
                                                            SvgIcon { path_html: ICON_KEYBOARD, size: 14 }
                                                            span { {if vi { "Phím tắt điều khiển nhanh" } else { "Keyboard Shortcuts" }} }
                                                        }
                                                        div {
                                                            class: "shortcut-grid",
                                                            div { class: "shortcut-item", span { {if vi { "Phát / Tạm dừng" } else { "Play / Pause" }} } span { class: "shortcut-kbd", "Space" } }
                                                            div { class: "shortcut-item", span { {if vi { "Tìm kiếm nhanh" } else { "Quick Search" }} } span { class: "shortcut-kbd", "Ctrl+K / /" } }
                                                            div { class: "shortcut-item", span { {if vi { "Trước / Tiếp" } else { "Prev / Next" }} } span { class: "shortcut-kbd", "Ctrl+← / →" } }
                                                            div { class: "shortcut-item", span { {if vi { "Tăng / Giảm âm lượng" } else { "Volume" }} } span { class: "shortcut-kbd", "Ctrl+↑ / ↓" } }
                                                            div { class: "shortcut-item", span { {if vi { "Tắt / Mở tiếng" } else { "Mute" }} } span { class: "shortcut-kbd", "M" } }
                                                            div { class: "shortcut-item", span { {if vi { "Đóng hộp thoại" } else { "Close Modal" }} } span { class: "shortcut-kbd", "Esc" } }
                                                        }
                                                    }
                                                }
                                            }

                                            section {
                                                id: "settings-sec-language",
                                                class: "settings-section",
                                                div {
                                                    h2 { class: "settings-section-title", {if vi { "Ngôn ngữ hiển thị" } else { "Display Language" }} }
                                                    p { class: "settings-section-sub", {if vi { "Chọn ngôn ngữ giao diện cho toàn bộ ứng dụng Spytify Ferrum." } else { "Select the interface language for Spytify Ferrum." }} }
                                                }
                                                div {
                                                    class: "settings-panel",
                                                    div {
                                                        class: "settings-row",
                                                        div {
                                                            class: "settings-lang-grid",
                                                            style: "width:100%;",
                                                            for (l_code, l_name, l_sub) in [("vi", "Tiếng Việt", "Việt Nam • VI"), ("en", "English", "United States • EN")] {
                                                                {
                                                                    let is_l = language() == l_code;
                                                                    let db_l = svc_pref_lang.db.clone();
                                                                    let code_s = l_code.to_string();
                                                                    rsx! {
                                                                        button {
                                                                            key: "{l_code}",
                                                                            class: if is_l { "settings-theme-card active" } else { "settings-theme-card" },
                                                                            style: "justify-content:space-between;padding:12px 14px;",
                                                                            onclick: move |_| {
                                                                                language.set(code_s.clone());
                                                                                if let Some(ref db) = db_l {
                                                                                    let _ = db.kv_set("ferrum_prefs", "language", &code_s);
                                                                                }
                                                                            },
                                                                            div {
                                                                                div { style: "font-size:12.5px;font-weight:600;", "{l_name}" }
                                                                                div { style: "font-size:11px;color:var(--text-muted);margin-top:2px;", "{l_sub}" }
                                                                            }
                                                                            if is_l {
                                                                                span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_CHECK, size: 14 } }
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            section {
                                                id: "settings-sec-history",
                                                class: "settings-section",
                                                div {
                                                    h2 { class: "settings-section-title", {if vi { "Lịch sử & Thống kê" } else { "History & Statistics" }} }
                                                    p { class: "settings-section-sub", {if vi { "Tổng hợp lượt nghe, danh sách yêu thích và các bài hát vừa phát gần đây." } else { "Summary of plays, favorite tracks, and recently played songs." }} }
                                                }
                                                div {
                                                    class: "settings-stat-grid",
                                                    div {
                                                        class: "settings-panel",
                                                        style: "padding:14px 16px;",
                                                        div { style: "font-size:11px;color:var(--text-muted);", {if vi { "Tổng lượt phát" } else { "Total Plays" }} }
                                                        div { style: "font-size:20px;font-weight:700;margin-top:4px;", "{stats_plays()}" }
                                                    }
                                                    div {
                                                        class: "settings-panel",
                                                        style: "padding:14px 16px;",
                                                        div { style: "font-size:11px;color:var(--text-muted);", {if vi { "Bài hát yêu thích" } else { "Favorites" }} }
                                                        div { style: "font-size:20px;font-weight:700;margin-top:4px;", "{favorites().len()}" }
                                                    }
                                                    div {
                                                        class: "settings-panel",
                                                        style: "padding:14px 16px;",
                                                        div { style: "font-size:11px;color:var(--text-muted);", "Albums" }
                                                        div { style: "font-size:20px;font-weight:700;margin-top:4px;", "{albums().len()}" }
                                                    }
                                                }
                                                div {
                                                    class: "settings-panel",
                                                    div {
                                                        class: "settings-row",
                                                        span { style: "font-size:12px;font-weight:600;", {if vi { "Phát gần đây" } else { "Recently Played" }} }
                                                        span { style: "font-size:11px;color:var(--text-muted);", {if vi { "Nhấn để phát lại" } else { "Click to replay" }} }
                                                    }
                                                    if hist_snap.is_empty() {
                                                        div { class: "settings-row", style: "justify-content:center;color:var(--text-muted);font-size:12px;", {if vi { "Chưa có lịch sử phát nhạc." } else { "No listening history yet." }} }
                                                    } else {
                                                        for ht in hist_snap.iter().take(15) {
                                                            {
                                                                let ht_c = ht.clone();
                                                                let mut play_row = play_hist.clone();
                                                                rsx! {
                                                                    div {
                                                                        key: "hist_{ht.id}",
                                                                        class: "settings-row",
                                                                        style: "padding:10px 16px;cursor:pointer;",
                                                                        onclick: move |_| play_row(ht_c.clone()),
                                                                        div {
                                                                            style: "display:flex;align-items:center;gap:10px;min-width:0;flex:1;",
                                                                            div {
                                                                                class: "track-cover",
                                                                                style: "width:34px;height:34px;",
                                                                                if let Some(ref cov) = ht.cover_art {
                                                                                    img { src: "{cov}" }
                                                                                } else {
                                                                                    SvgIcon { path_html: ICON_MUSIC, size: 14 }
                                                                                }
                                                                            }
                                                                            div {
                                                                                class: "track-meta",
                                                                                div { class: "track-title", "{ht.title}" }
                                                                                div { class: "track-artist", "{ht.artist}" }
                                                                            }
                                                                        }
                                                                        span { class: "{source_badge_class(&ht.source)}", "{source_badge_label(&ht.source)}" }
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
                                    {render_track_table(&shown_search, &cur_track, is_playing(), true, false, Some(table_sort), vi, &favorite_ids(), queue, downloading_track_id().as_deref(), &downloaded_track_ids(), play_track_now.clone(), toggle_favorite.clone(), open_add_to_album.clone(), handle_download_track.clone())}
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
                                {render_track_table(&shown, &cur_track, is_playing(), true, false, Some(table_sort), vi, &favorite_ids(), queue, downloading_track_id().as_deref(), &downloaded_track_ids(), play_track_now.clone(), toggle_favorite.clone(), open_add_to_album.clone(), handle_download_track.clone())}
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
                                    {render_track_table(&shown, &cur_track, is_playing(), true, false, Some(table_sort), vi, &favorite_ids(), queue, downloading_track_id().as_deref(), &downloaded_track_ids(), play_track_now.clone(), toggle_favorite.clone(), open_add_to_album.clone(), handle_download_track.clone())}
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
                                    {render_track_table(&shown, &cur_track, is_playing(), true, false, Some(table_sort), vi, &favorite_ids(), queue, downloading_track_id().as_deref(), &downloaded_track_ids(), play_track_now.clone(), toggle_favorite.clone(), open_add_to_album.clone(), handle_download_track.clone())}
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
                                    {render_track_table(&shown, &cur_track, is_playing(), true, false, Some(table_sort), vi, &favorite_ids(), queue, downloading_track_id().as_deref(), &downloaded_track_ids(), play_track_now.clone(), toggle_favorite.clone(), open_add_to_album.clone(), handle_download_track.clone())}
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
                                {render_track_table(&shown, &cur_track, is_playing(), true, false, Some(table_sort), vi, &favorite_ids(), queue, downloading_track_id().as_deref(), &downloaded_track_ids(), play_track_now.clone(), toggle_favorite.clone(), open_add_to_album.clone(), handle_download_track.clone())}
                            }
                        }

                        AppView::Queue => {
                            let list = queue().tracks.clone();
                            rsx! {
                                h2 { style: "font-size:20px;font-weight:700;margin-bottom:14px;", {if vi { format!("Hàng đợi phát ({})", list.len()) } else { format!("Play Queue ({})", list.len()) }} }
                                {render_track_table(&list, &cur_track, is_playing(), true, false, Some(table_sort), vi, &favorite_ids(), queue, downloading_track_id().as_deref(), &downloaded_track_ids(), play_track_now.clone(), toggle_favorite.clone(), open_add_to_album.clone(), handle_download_track.clone())}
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
                            let peers_map = online_peers();
                            let mut merged_peers: Vec<(SpyJamProfile, bool, Option<String>)> = Vec::new();
                            let mut seen_peer_ids = HashSet::new();
                            for prof in spyjam_profiles().iter() {
                                if prof.id == svc.user_id || prof.id.starts_with("usr_custom_") {
                                    continue;
                                }
                                if seen_peer_ids.insert(prof.id.clone()) {
                                    let on = peers_map.get(&prof.id);
                                    merged_peers.push((
                                        prof.clone(),
                                        on.is_some(),
                                        on.and_then(|o| o.listening.clone()),
                                    ));
                                }
                            }
                            for peer in peers_map.values() {
                                if peer.id != svc.user_id && seen_peer_ids.insert(peer.id.clone()) {
                                    merged_peers.push((
                                        SpyJamProfile {
                                            id: peer.id.clone(),
                                            username: peer.username.clone(),
                                            display_name: peer.display_name.clone(),
                                            avatar: None,
                                            bio: None,
                                        },
                                        true,
                                        peer.listening.clone(),
                                    ));
                                }
                            }
                            merged_peers.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.display_name.cmp(&b.0.display_name)));
                            let online_count = merged_peers.iter().filter(|p| p.1).count();
                            let all_count = merged_peers.len();
                            let follow_set = following_ids();
                            let follow_count = follow_set.len();
                            let pending_req_count = incoming_followers()
                                .iter()
                                .filter(|e| !follow_set.contains(&e.follower_id))
                                .count()
                                + incoming_server_invites().len();
                            let fq = spyjam_friend_search().trim().to_lowercase();
                            let svc_srv = svc.clone();
                            let svc_chat = svc.clone();
                            let svc_voice = svc.clone();
                            let svc_dm = svc.clone();
                            let svc_dm_call = svc.clone();
                            let svc_voice_btn = svc.clone();
                            let svc_vbar = svc.clone();
                            let mut play_bot_cb = play_track_now.clone();
                            let play_listen_cb = play_track_now.clone();
                            let srv_header_name = active_srv
                                .as_ref()
                                .map(|s| s.name.clone())
                                .unwrap_or_else(|| "Spy Jam".to_string());
                            let ch_header_name = active_ch
                                .as_ref()
                                .map(|c| c.name.clone())
                                .unwrap_or_else(|| "general".to_string());
                            let mic_btn_lbl = if voice_muted() { "Bật Mic" } else { "Tắt Mic" };
                            let deaf_btn_lbl = if voice_deafened() { "Bật loa" } else { "Tắt loa" };
                            let speakers_now = voice_speaking_ids();
                            let lk_parts_now = voice_lk_participants();
                            let vpeers_now = voice_peers();
                            let unread_dms = unread_dm_senders();

                            rsx! {
                                div {
                                    class: "spyjam-layout",

                                    // Column 1: Discord-style Server Rail (64px)
                                    div {
                                        class: "spyjam-server-strip",
                                        "data-tour": "spyjam-rail",
                                        div {
                                            class: if spyjam_friends_mode() { "srv-pill-wrap active" } else { "srv-pill-wrap" },
                                            div { class: "srv-pill-indicator" }
                                            button {
                                                class: "srv-icon-btn",
                                                title: if vi { "Spy Jam — Bạn bè & Tin nhắn trực tiếp" } else { "Spy Jam — Friends & Direct Messages" },
                                                onclick: move |_| spyjam_friends_mode.set(true),
                                                span {
                                                    class: "spyjam-nav-mask",
                                                    style: "width:22px;height:22px;-webkit-mask-image:url('{spyjam_icon_url}');mask-image:url('{spyjam_icon_url}');",
                                                }
                                            }
                                        }
                                        div { class: "srv-divider" }
                                        for srv in srvs.iter() {
                                            {
                                                let is_srv_sel = !spyjam_friends_mode() && active_srv.as_ref().map(|a| &a.id) == Some(&srv.id);
                                                let is_official = srv.id == OFFICIAL_COMMUNITY_SERVER_ID;
                                                let rail_btn_cls = if is_official { "srv-icon-btn official" } else { "srv-icon-btn" };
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
                                                            class: "{rail_btn_cls}",
                                                            title: "{srv.name}",
                                                            onclick: move |_| {
                                                                spyjam_friends_mode.set(false);
                                                                selected_server_id.set(Some(sid.clone()));
                                                                selected_channel_id.set(cid.clone());
                                                                if let Some(ref rt) = s.rt_handle {
                                                                    rt.set_active_server(sid.clone());
                                                                }
                                                                if let Some(ch_id) = cid.clone() {
                                                                    let cfg = s.cloud_cfg.clone();
                                                                    let sid_c = sid.clone();
                                                                    spawn(async move {
                                                                        let mut msgs = fetch_channel_messages(cfg, sid_c.clone(), ch_id.clone(), 50)
                                                                            .await
                                                                            .map(|(_, _, rows)| rows)
                                                                            .unwrap_or_default();
                                                                        if sid_c == OFFICIAL_COMMUNITY_SERVER_ID
                                                                            && ch_id == OFFICIAL_COMMUNITY_WELCOME_CHANNEL_ID
                                                                            && msgs.is_empty()
                                                                        {
                                                                            msgs.push(build_official_welcome_message());
                                                                        }
                                                                        spyjam_messages.set(msgs);
                                                                    });
                                                                }
                                                            },
                                                            if is_official {
                                                                SvgIcon { path_html: ICON_HEADPHONES, size: 18 }
                                                            } else {
                                                                "{abbr}"
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        button {
                                            class: "srv-add-btn",
                                            title: if vi { "Tạo máy chủ mới" } else { "Create Server" },
                                            onclick: move |_| show_create_server_modal.set(true),
                                            SvgIcon { path_html: ICON_PLUS, size: 17 }
                                        }
                                        button {
                                            class: "ghost-icon-btn",
                                            title: if vi { "Làm mới danh sách" } else { "Refresh Spy Jam" },
                                            onclick: {
                                                let cfg = svc.cloud_cfg.clone();
                                                let uid_r = svc.user_id.clone();
                                                let db_r = svc.db.clone();
                                                let uname_r = svc.username.clone();
                                                move |_| {
                                                    let c = cfg.clone();
                                                    let u = uid_r.clone();
                                                    let d = db_r.clone();
                                                    let un = uname_r.clone();
                                                    spawn(async move {
                                                        let mut list = fetch_cloud_servers(c.clone()).await.unwrap_or_default();
                                                        let opted_out = is_official_server_opted_out(&d, &u);
                                                        ensure_official_server_in_list(&mut list, &u, &un, opted_out);
                                                        spyjam_servers.set(list);
                                                        if let Ok(profs) = fetch_cloud_profiles(c.clone()).await {
                                                            spyjam_profiles.set(profs);
                                                        }
                                                        if let Ok((f_ids, f_edges)) = fetch_cloud_follow_graph(c.clone(), u.clone()).await {
                                                            following_ids.set(f_ids.into_iter().collect());
                                                            incoming_followers.set(f_edges);
                                                        }
                                                        if let Ok(invs) = fetch_cloud_server_invites(c, u).await {
                                                            incoming_server_invites.set(invs);
                                                        }
                                                    });
                                                }
                                            },
                                            SvgIcon { path_html: ICON_REFRESH, size: 14 }
                                        }
                                    }

                                    // Column 2: Friends/DMs Column OR Server Channels Column (232px)
                                    div {
                                        class: "spyjam-channel-col",
                                        "data-tour": "spyjam-channels",
                                        if spyjam_friends_mode() {
                                            div {
                                                class: "spyjam-srv-header",
                                                span { {if vi { "Bạn bè" } else { "Friends" }} }
                                                if rt_connected() {
                                                    span { class: "emerald-dot" }
                                                }
                                            }
                                            div {
                                                style: "flex:1;overflow-y:auto;padding:8px 10px;display:flex;flex-direction:column;gap:3px;",
                                                for (t_key, t_lbl, t_cnt, t_ico) in [
                                                    ("online", if vi { "Trực tuyến" } else { "Online" }, Some(online_count), ICON_RADIO),
                                                    ("all", if vi { "Tất cả bạn bè" } else { "All Friends" }, Some(all_count), ICON_USERS),
                                                    ("following", if vi { "Đang theo dõi" } else { "Following" }, Some(follow_count), ICON_USER_CHECK),
                                                    ("add", if vi { "Thêm bạn mới" } else { "Add Friend" }, if pending_req_count > 0 { Some(pending_req_count) } else { None }, ICON_USER_PLUS),
                                                ] {
                                                    {
                                                        let is_sel = active_dm_user().is_none() && spyjam_friends_tab() == t_key;
                                                        let tk = t_key.to_string();
                                                        let is_add_badge = t_key == "add" && pending_req_count > 0;
                                                        rsx! {
                                                            button {
                                                                key: "ftab_{t_key}",
                                                                class: if is_sel { "spyjam-friends-nav-btn active" } else { "spyjam-friends-nav-btn" },
                                                                onclick: move |_| {
                                                                    active_dm_user.set(None);
                                                                    spyjam_friends_tab.set(tk.clone());
                                                                },
                                                                div {
                                                                    style: "display:flex;align-items:center;gap:8px;",
                                                                    SvgIcon { path_html: t_ico, size: 13 }
                                                                    span { "{t_lbl}" }
                                                                }
                                                                if let Some(cnt) = t_cnt {
                                                                    if is_add_badge {
                                                                        span { class: "badge-pill badge-emerald", "{cnt}" }
                                                                    } else {
                                                                        span { style: "font-size:11px;color:var(--text-muted);", "{cnt}" }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }

                                                div {
                                                    class: "nav-group-row",
                                                    style: "padding:12px 4px 4px;",
                                                    {if vi { "TIN NHẮN TRỰC TIẾP" } else { "DIRECT MESSAGES" }}
                                                }
                                                for (prof, is_on, listening_opt) in merged_peers.iter() {
                                                    {
                                                        let is_dm_sel = active_dm_user().as_ref().map(|u| &u.id) == Some(&prof.id);
                                                        let has_unread = unread_dms.contains(&prof.id);
                                                        let p_clone = prof.clone();
                                                        let sub_txt = if let Some(ref tr_name) = listening_opt {
                                                            format!("♪ {tr_name}")
                                                        } else if prof.username.is_empty() {
                                                            "Spytify Agent".to_string()
                                                        } else {
                                                            format!("@{}", prof.username)
                                                        };
                                                        let initial = prof.display_name.chars().next().unwrap_or('S').to_uppercase().to_string();
                                                        let disp = if prof.display_name.is_empty() { prof.username.clone() } else { prof.display_name.clone() };
                                                        let cfg = svc.cloud_cfg.clone();
                                                        let db_dm = svc.db.clone();
                                                        let my_id = svc.user_id.clone();
                                                        rsx! {
                                                            div {
                                                                key: "dm_{prof.id}",
                                                                class: if is_dm_sel { "spyjam-dm-item active" } else { "spyjam-dm-item" },
                                                                onclick: move |_| {
                                                                    let room = dm_room_id(&my_id, &p_clone.id);
                                                                    unread_dm_senders.write().remove(&p_clone.id);
                                                                    active_dm_user.set(Some(p_clone.clone()));
                                                                    dm_messages.set(load_dm_local(&db_dm, &room));
                                                                    let c = cfg.clone();
                                                                    spawn(async move {
                                                                        if let Ok(rows) = fetch_dm_messages(c, room, 60).await {
                                                                            if !rows.is_empty() {
                                                                                dm_messages.set(rows);
                                                                            }
                                                                        }
                                                                    });
                                                                },
                                                                div {
                                                                    style: "display:flex;align-items:center;gap:8px;min-width:0;flex:1;",
                                                                    div {
                                                                        class: "spyjam-avatar-wrap",
                                                                        if let Some(ref av) = prof.avatar.as_ref().filter(|s| !s.is_empty()) {
                                                                            img { src: "{av}" }
                                                                        } else {
                                                                            span { "{initial}" }
                                                                        }
                                                                        span { class: if *is_on { "spyjam-status-dot online" } else { "spyjam-status-dot" } }
                                                                    }
                                                                    div {
                                                                        class: "track-meta",
                                                                        div { style: "font-size:12px;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "{disp}" }
                                                                        div { style: "font-size:10px;color:var(--text-muted);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "{sub_txt}" }
                                                                    }
                                                                    if has_unread {
                                                                        span { class: "dm-unread-dot" }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        } else {
                                            div {
                                                class: "spyjam-srv-header",
                                                div {
                                                    style: "display:flex;align-items:center;gap:6px;min-width:0;",
                                                    if rt_connected() {
                                                        span { class: "emerald-dot" }
                                                    }
                                                    span { class: "nav-item-label", "{srv_header_name}" }
                                                }
                                                if let Some(ref srv_h) = active_srv {
                                                    {
                                                        let is_off_h = srv_h.id == OFFICIAL_COMMUNITY_SERVER_ID;
                                                        let db_opt_leave = svc.db.clone();
                                                        let uid_opt_leave = svc.user_id.clone();
                                                        rsx! {
                                                            div {
                                                                class: "srv-header-actions",
                                                                if is_off_h {
                                                                    button {
                                                                        class: "ghost-icon-btn",
                                                                        style: "width:24px;height:24px;color:#f87171;",
                                                                        title: if vi { "Rời Cộng đồng Spytify" } else { "Leave Official Community" },
                                                                        onclick: move |_| {
                                                                            if let Some(ref db) = db_opt_leave {
                                                                                let _ = db.kv_set("ferrum_official_optout", &uid_opt_leave, "1");
                                                                            }
                                                                            let mut next_id = None;
                                                                            let mut next_ch = None;
                                                                            {
                                                                                let mut list = spyjam_servers.write();
                                                                                list.retain(|s| s.id != OFFICIAL_COMMUNITY_SERVER_ID);
                                                                                if let Some(first) = list.first() {
                                                                                    next_id = Some(first.id.clone());
                                                                                    next_ch = first.channels.iter().find(|c| c.kind != "voice").or_else(|| first.channels.first()).map(|c| c.id.clone());
                                                                                }
                                                                            }
                                                                            selected_server_id.set(next_id);
                                                                            selected_channel_id.set(next_ch);
                                                                        },
                                                                        SvgIcon { path_html: ICON_LOGOUT, size: 13 }
                                                                    }
                                                                }
                                                                button {
                                                                    class: "ghost-icon-btn",
                                                                    style: "width:24px;height:24px;",
                                                                    title: if vi { "Mời bạn bè vào máy chủ" } else { "Invite friends" },
                                                                    onclick: move |_| show_invite_server_modal.set(true),
                                                                    SvgIcon { path_html: ICON_USER_PLUS, size: 13 }
                                                                }
                                                                button {
                                                                    class: "ghost-icon-btn",
                                                                    style: "width:24px;height:24px;",
                                                                    title: if vi { "Tạo kênh mới" } else { "Create channel" },
                                                                    onclick: move |_| {
                                                                        new_channel_name.set(String::new());
                                                                        show_create_channel_modal.set(true);
                                                                    },
                                                                    SvgIcon { path_html: ICON_PLUS, size: 13 }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                            div {
                                                style: "flex:1;overflow-y:auto;padding:8px 10px;display:flex;flex-direction:column;gap:3px;",
                                                if let Some(ref srv) = active_srv {
                                                    {
                                                        let text_ch_count = srv.channels.iter().filter(|c| c.kind != "voice").count();
                                                        let voice_ch_count = srv.channels.iter().filter(|c| c.kind == "voice").count();
                                                        let srv_del_cfg = svc.cloud_cfg.clone();
                                                        let srv_del_v_cfg = svc.cloud_cfg.clone();
                                                        rsx! {
                                                            div { class: "nav-group-row", style: "padding:6px 4px 2px;", {if vi { "KÊNH CHAT" } else { "TEXT CHANNELS" }} }
                                                            for ch in srv.channels.iter().filter(|c| c.kind != "voice") {
                                                                {
                                                                    let sid_del = srv.id.clone();
                                                                    let cid_del = ch.id.clone();
                                                                    let cfg_del = srv_del_cfg.clone();
                                                                    rsx! {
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
                                                                                        let mut msgs = fetch_channel_messages(c, sid_c.clone(), cid_c.clone(), 50)
                                                                                            .await
                                                                                            .map(|(_, _, rows)| rows)
                                                                                            .unwrap_or_default();
                                                                                        if sid_c == OFFICIAL_COMMUNITY_SERVER_ID
                                                                                            && cid_c == OFFICIAL_COMMUNITY_WELCOME_CHANNEL_ID
                                                                                            && msgs.is_empty()
                                                                                        {
                                                                                            msgs.push(build_official_welcome_message());
                                                                                        }
                                                                                        spyjam_messages.set(msgs);
                                                                                    });
                                                                                }
                                                                            },
                                                                            div {
                                                                                class: "nav-item-left",
                                                                                SvgIcon { path_html: ICON_HASH, size: 13 }
                                                                                span { class: "nav-item-label", "{ch.name}" }
                                                                            }
                                                                            if text_ch_count > 1 {
                                                                                span {
                                                                                    class: "ch-del-btn",
                                                                                    title: if vi { "Xóa kênh" } else { "Delete channel" },
                                                                                    onclick: move |e| {
                                                                                        e.stop_propagation();
                                                                                        let mut updated_srv = None;
                                                                                        {
                                                                                            let mut list = spyjam_servers.write();
                                                                                            if let Some(s) = list.iter_mut().find(|s| s.id == sid_del) {
                                                                                                s.channels.retain(|c| c.id != cid_del);
                                                                                                if selected_channel_id().as_deref() == Some(cid_del.as_str()) {
                                                                                                    selected_channel_id.set(s.channels.first().map(|c| c.id.clone()));
                                                                                                }
                                                                                                updated_srv = Some(s.clone());
                                                                                            }
                                                                                        }
                                                                                        if let Some(us) = updated_srv {
                                                                                            let c = cfg_del.clone();
                                                                                            spawn(async move { let _ = update_cloud_server(c, &us).await; });
                                                                                        }
                                                                                    },
                                                                                    SvgIcon { path_html: ICON_TRASH, size: 11 }
                                                                                }
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                            div { class: "nav-group-row", style: "padding:10px 4px 2px;", {if vi { "PHÒNG THOẠI" } else { "VOICE ROOMS" }} }
                                                            for ch in srv.channels.iter().filter(|c| c.kind == "voice") {
                                                                {
                                                                    let is_sel_ch = active_ch.as_ref().map(|a| &a.id) == Some(&ch.id);
                                                                    let is_in_this_v = active_voice().as_ref().map(|v| v.0 == srv.id && v.1 == ch.id).unwrap_or(false);
                                                                    let sid_del = srv.id.clone();
                                                                    let cid_del = ch.id.clone();
                                                                    let cfg_del = srv_del_v_cfg.clone();
                                                                    let ch_vpeers: Vec<&VoicePeer> = vpeers_now.values().filter(|vp| vp.channel_id == ch.id).collect();
                                                                    let self_speaking = speakers_now.contains(&svc.user_id);
                                                                    let v_nav_cls = if is_sel_ch || is_in_this_v { "nav-item active" } else { "nav-item" };
                                                                    let v_ico_style = if is_in_this_v { "color:var(--emerald);display:flex;" } else { "color:#71717a;display:flex;" };
                                                                    rsx! {
                                                                        div {
                                                                            key: "vwrap_{ch.id}",
                                                                            style: "display:flex;flex-direction:column;gap:2px;",
                                                                            button {
                                                                                key: "{ch.id}",
                                                                                class: "{v_nav_cls}",
                                                                                onclick: {
                                                                                    let sid = srv.id.clone();
                                                                                    let cid = ch.id.clone();
                                                                                    let cname = ch.name.clone();
                                                                                    let s = svc_voice.clone();
                                                                                    let dname_now = profile_name();
                                                                                    move |_| {
                                                                                        selected_channel_id.set(Some(cid.clone()));
                                                                                        if is_in_this_v {
                                                                                            return;
                                                                                        }
                                                                                        let room = format!("spytify_{sid}_{cid}");
                                                                                        active_voice.set(Some((sid.clone(), cid.clone(), cname.clone())));
                                                                                        dm_call_connected.set(false);
                                                                                        outgoing_call_target.set(None);
                                                                                        let _ = document::eval("window.__spytifyVoice && window.__spytifyVoice.stopRingtone();");
                                                                                        if let Some(ref rt) = s.rt_handle {
                                                                                            rt.set_voice_state(sid.clone(), cid.clone(), voice_muted());
                                                                                        }
                                                                                        if s.cloud_cfg.is_livekit_ready() {
                                                                                            if let Ok(tok) = create_livekit_token(
                                                                                                &s.cloud_cfg.livekit_api_key,
                                                                                                &s.cloud_cfg.livekit_api_secret,
                                                                                                &room,
                                                                                                &s.user_id,
                                                                                                &dname_now,
                                                                                                3600,
                                                                                            ) {
                                                                                                join_livekit_voice_js(&s.cloud_cfg.livekit_url, &tok, &room, !voice_muted() && !voice_deafened());
                                                                                            }
                                                                                        }
                                                                                    }
                                                                                },
                                                                                div {
                                                                                    class: "nav-item-left",
                                                                                    span { style: "{v_ico_style}", SvgIcon { path_html: ICON_VOLUME, size: 13 } }
                                                                                    span { class: "nav-item-label", "{ch.name}" }
                                                                                }
                                                                                if voice_ch_count > 1 {
                                                                                    span {
                                                                                        class: "ch-del-btn",
                                                                                        title: if vi { "Xóa phòng thoại" } else { "Delete voice room" },
                                                                                        onclick: move |e| {
                                                                                            e.stop_propagation();
                                                                                            let mut updated_srv = None;
                                                                                            {
                                                                                                let mut list = spyjam_servers.write();
                                                                                                if let Some(s) = list.iter_mut().find(|s| s.id == sid_del) {
                                                                                                    s.channels.retain(|c| c.id != cid_del);
                                                                                                    updated_srv = Some(s.clone());
                                                                                                }
                                                                                            }
                                                                                            if let Some(us) = updated_srv {
                                                                                                let c = cfg_del.clone();
                                                                                                spawn(async move { let _ = update_cloud_server(c, &us).await; });
                                                                                            }
                                                                                        },
                                                                                        SvgIcon { path_html: ICON_TRASH, size: 11 }
                                                                                    }
                                                                                }
                                                                            }
                                                                            if is_in_this_v {
                                                                                div {
                                                                                    class: if self_speaking { "voice-peer-row voice-speaking" } else { "voice-peer-row" },
                                                                                    span { class: "voice-peer-dot" }
                                                                                    span { style: "flex:1;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;", "{profile_name()}" }
                                                                                    if voice_muted() {
                                                                                        SvgIcon { path_html: ICON_MIC_OFF, size: 11 }
                                                                                    }
                                                                                }
                                                                                for (lk_id, lk_name) in lk_parts_now.iter() {
                                                                                    if !ch_vpeers.iter().any(|vp| &vp.id == lk_id) {
                                                                                        div {
                                                                                            key: "lkvp_{lk_id}",
                                                                                            class: if speakers_now.contains(lk_id) { "voice-peer-row voice-speaking" } else { "voice-peer-row" },
                                                                                            span { class: "voice-peer-dot" }
                                                                                            span { "{lk_name}" }
                                                                                        }
                                                                                    }
                                                                                }
                                                                            }
                                                                            for vp in ch_vpeers.iter() {
                                                                                div {
                                                                                    key: "vp_{vp.id}",
                                                                                    class: if speakers_now.contains(&vp.id) { "voice-peer-row voice-speaking" } else { "voice-peer-row" },
                                                                                    span { class: "voice-peer-dot" }
                                                                                    span { style: "flex:1;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;", "{vp.display_name}" }
                                                                                    if vp.muted {
                                                                                        SvgIcon { path_html: ICON_MIC_OFF, size: 11 }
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
                                        }
                                        if let Some((ref vsid, ref vcid, ref cname)) = active_voice() {
                                            {
                                                let vsid_nav = vsid.clone();
                                                let vcid_nav = vcid.clone();
                                                let vsid_leave = vsid.clone();
                                                let rt_leave = svc_vbar.rt_handle.clone();
                                                let rt_mic = svc_vbar.rt_handle.clone();
                                                let rt_deaf = svc_vbar.rt_handle.clone();
                                                let vbar_status = if voice_lk_connecting() {
                                                    if vi { "Đang kết nối..." } else { "Connecting..." }
                                                } else if voice_lk_connected() {
                                                    if vi { "Đã kết nối thoại" } else { "Voice Connected" }
                                                } else {
                                                    if vi { "Đang trong phòng" } else { "In Voice" }
                                                };
                                                let mic_mini_cls = if voice_muted() { "voice-mini-act danger" } else { "voice-mini-act" };
                                                let deaf_mini_cls = if voice_deafened() { "voice-mini-act danger" } else { "voice-mini-act" };
                                                let scr_mini_cls = if voice_screen_sharing() { "voice-mini-act active-white" } else { "voice-mini-act" };
                                                rsx! {
                                                    div {
                                                        class: "voice-connected-bar",
                                                        div {
                                                            class: "voice-connected-top",
                                                            button {
                                                                class: "voice-connected-info",
                                                                title: if vi { "Bấm để quay về phòng thoại" } else { "Click to open voice room" },
                                                                onclick: move |_| {
                                                                    spyjam_friends_mode.set(false);
                                                                    selected_server_id.set(Some(vsid_nav.clone()));
                                                                    selected_channel_id.set(Some(vcid_nav.clone()));
                                                                },
                                                                span { style: "color:#34d399;display:flex;flex-shrink:0;", SvgIcon { path_html: ICON_SIGNAL, size: 14 } }
                                                                div {
                                                                    style: "min-width:0;flex:1;",
                                                                    div {
                                                                        style: "font-size:11.5px;font-weight:700;display:flex;align-items:center;gap:5px;color:var(--text-primary);",
                                                                        span { "{vbar_status}" }
                                                                        if voice_lk_connected() {
                                                                            span { style: "font-size:10px;color:#71717a;font-weight:500;", "18ms" }
                                                                        }
                                                                    }
                                                                    div { style: "font-size:10.5px;color:var(--text-muted);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "{cname}" }
                                                                }
                                                            }
                                                            button {
                                                                class: "voice-connected-disconnect",
                                                                title: if vi { "Ngắt kết nối" } else { "Disconnect" },
                                                                onclick: move |_| {
                                                                    let _ = document::eval("window.__spytifyVoice && (window.__spytifyVoice.stopRingtone(), window.__spytifyVoice.leave());");
                                                                    if let Some(ref r) = rt_leave {
                                                                        r.leave_voice(vsid_leave.clone());
                                                                    }
                                                                    active_voice.set(None);
                                                                    dm_call_connected.set(false);
                                                                    outgoing_call_target.set(None);
                                                                    voice_muted.set(false);
                                                                    voice_deafened.set(false);
                                                                    voice_screen_sharing.set(false);
                                                                    voice_remote_screen.set(String::new());
                                                                },
                                                                SvgIcon { path_html: ICON_PHONE_OFF, size: 13 }
                                                            }
                                                        }
                                                        div {
                                                            class: "voice-connected-actions",
                                                            button {
                                                                class: "{mic_mini_cls}",
                                                                title: "{mic_btn_lbl}",
                                                                onclick: move |_| {
                                                                    let next = !voice_muted();
                                                                    voice_muted.set(next);
                                                                    let _ = document::eval(&format!("window.__spytifyVoice && window.__spytifyVoice.setMuted({next});"));
                                                                    if let (Some((sid, cid, _)), Some(ref r)) = (active_voice(), &rt_mic) {
                                                                        r.set_voice_state(sid, cid, next);
                                                                    }
                                                                },
                                                                SvgIcon { path_html: if voice_muted() { ICON_MIC_OFF } else { ICON_MIC }, size: 13 }
                                                            }
                                                            button {
                                                                class: "{deaf_mini_cls}",
                                                                title: "{deaf_btn_lbl}",
                                                                onclick: move |_| {
                                                                    let next = !voice_deafened();
                                                                    voice_deafened.set(next);
                                                                    if next { voice_muted.set(true); }
                                                                    let _ = document::eval(&format!("window.__spytifyVoice && window.__spytifyVoice.setDeafened({next});"));
                                                                    if let (Some((sid, cid, _)), Some(ref r)) = (active_voice(), &rt_deaf) {
                                                                        r.set_voice_state(sid, cid, voice_muted());
                                                                    }
                                                                },
                                                                SvgIcon { path_html: if voice_deafened() { ICON_HEADPHONES_OFF } else { ICON_HEADPHONES }, size: 13 }
                                                            }
                                                            button {
                                                                class: "{scr_mini_cls}",
                                                                title: if voice_screen_sharing() {
                                                                    if vi { "Dừng chia sẻ màn hình" } else { "Stop Screen Share" }
                                                                } else {
                                                                    if vi { "Chia sẻ màn hình" } else { "Share Screen" }
                                                                },
                                                                onclick: move |_| {
                                                                    let want = !voice_screen_sharing();
                                                                    let fps = voice_screen_fps();
                                                                    let _ = document::eval(&format!("window.__spytifyVoice && window.__spytifyVoice.setScreenShare({want}, {fps});"));
                                                                },
                                                                SvgIcon { path_html: ICON_MONITOR, size: 13 }
                                                            }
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
                                                    div { style: "font-size:10px;color:var(--text-muted);", "{active_user_label()}" }
                                                }
                                            }
                                            div {
                                                style: "display:flex;align-items:center;gap:2px;flex-shrink:0;",
                                                button {
                                                    class: if voice_muted() { "ghost-icon-btn active" } else { "ghost-icon-btn" },
                                                    style: "width:26px;height:26px;",
                                                    title: "{mic_btn_lbl}",
                                                    onclick: {
                                                        let rt = svc.rt_handle.clone();
                                                        move |_| {
                                                            let next = !voice_muted();
                                                            voice_muted.set(next);
                                                            let _ = document::eval(&format!("window.__spytifyVoice && window.__spytifyVoice.setMuted({next});"));
                                                            if let (Some((sid, cid, _)), Some(ref r)) = (active_voice(), &rt) {
                                                                r.set_voice_state(sid, cid, next);
                                                            }
                                                        }
                                                    },
                                                    SvgIcon { path_html: if voice_muted() { ICON_MIC_OFF } else { ICON_MIC }, size: 13 }
                                                }
                                                button {
                                                    class: if voice_deafened() { "ghost-icon-btn active" } else { "ghost-icon-btn" },
                                                    style: "width:26px;height:26px;",
                                                    title: "{deaf_btn_lbl}",
                                                    onclick: {
                                                        let rt = svc.rt_handle.clone();
                                                        move |_| {
                                                            let next = !voice_deafened();
                                                            voice_deafened.set(next);
                                                            if next {
                                                                voice_muted.set(true);
                                                            }
                                                            let _ = document::eval(&format!("window.__spytifyVoice && window.__spytifyVoice.setDeafened({next});"));
                                                            if let (Some((sid, cid, _)), Some(ref r)) = (active_voice(), &rt) {
                                                                r.set_voice_state(sid, cid, voice_muted());
                                                            }
                                                        }
                                                    },
                                                    SvgIcon { path_html: if voice_deafened() { ICON_HEADPHONES_OFF } else { ICON_HEADPHONES }, size: 13 }
                                                }
                                            }
                                        }
                                    }

                                    // Column 3: DM Chat / Friends Directory OR Server Channel Chat
                                    div {
                                        class: "spyjam-center",
                                        if let Some(ref follow_pid) = listening_along_peer_id() {
                                            {
                                                let follow_name = peers_map
                                                    .get(follow_pid)
                                                    .map(|p| p.display_name.clone())
                                                    .unwrap_or_else(|| "bạn bè".to_string());
                                                rsx! {
                                                    div {
                                                        class: "listen-along-bar",
                                                        span { {if vi { format!("🎧 Đang nghe đồng bộ cùng {follow_name}") } else { format!("🎧 Listening along with {follow_name}") }} }
                                                        button {
                                                            class: "settings-btn-sec",
                                                            style: "padding:3px 10px;font-size:11px;",
                                                            onclick: move |_| listening_along_peer_id.set(None),
                                                            {if vi { "Dừng" } else { "Stop" }}
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        if let Some(ref wp) = active_watch_party() {
                                            {
                                                let wp_c = wp.clone();
                                                let mut play_wp = play_listen_cb.clone();
                                                rsx! {
                                                    div {
                                                        class: "watch-party-bar",
                                                        div {
                                                            style: "display:flex;align-items:center;gap:8px;min-width:0;",
                                                            SvgIcon { path_html: ICON_TV, size: 14 }
                                                            span { style: "font-weight:700;color:#fff;", "Watch Party:" }
                                                            span { style: "color:#d4d4d8;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "{wp.title} ({wp.host_name})" }
                                                        }
                                                        div {
                                                            style: "display:flex;align-items:center;gap:6px;flex-shrink:0;",
                                                            button {
                                                                class: "spyjam-listen-btn",
                                                                style: "padding:4px 10px;font-size:11px;",
                                                                onclick: move |_| {
                                                                    let seek_s = wp_c.position_secs.max(0.0);
                                                                    play_wp(Track {
                                                                        id: format!("yt_{}", wp_c.video_id),
                                                                        title: wp_c.title.clone(),
                                                                        artist: format!("Watch Party • {}", wp_c.host_name),
                                                                        album: "Watch Party".to_string(),
                                                                        duration_secs: 0,
                                                                        path_or_url: wp_c.video_id.clone(),
                                                                        cover_art: Some(format!("https://i.ytimg.com/vi/{}/hqdefault.jpg", wp_c.video_id)),
                                                                        source: TrackSource::YouTube,
                                                                        file_size_bytes: None,
                                                                    });
                                                                    show_mv_pip.set(true);
                                                                    let _ = document::eval("window.__spytifyPlayer && window.__spytifyPlayer.setMvVisible(true);");
                                                                    if seek_s > 2.0 {
                                                                        spawn(async move {
                                                                            tokio::time::sleep(Duration::from_millis(900)).await;
                                                                            let _ = document::eval(&format!("window.__spytifyPlayer && window.__spytifyPlayer.seek({seek_s});"));
                                                                        });
                                                                    }
                                                                },
                                                                {if vi { "Đồng bộ MV" } else { "Sync MV" }}
                                                            }
                                                            button {
                                                                class: "ghost-icon-btn",
                                                                style: "width:22px;height:22px;",
                                                                onclick: move |_| active_watch_party.set(None),
                                                                SvgIcon { path_html: ICON_CLOSE, size: 12 }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        if spyjam_friends_mode() {
                                            if let Some(ref partner) = active_dm_user() {
                                                {
                                                    let room_id = dm_room_id(&svc.user_id, &partner.id);
                                                    let dm_voice_id = format!("dm_voice_{room_id}");
                                                    let peer_live = peers_map.get(&partner.id).cloned();
                                                    let is_on = peer_live.is_some();
                                                    let listening_opt = peer_live.as_ref().and_then(|p| p.listening.clone());
                                                    let partner_disp = if partner.display_name.is_empty() { partner.username.clone() } else { partner.display_name.clone() };
                                                    let partner_init = partner_disp.chars().next().unwrap_or('S').to_uppercase().to_string();
                                                    let is_in_dm_call = active_voice().as_ref().map(|v| &v.1) == Some(&dm_voice_id);
                                                    let cfg_refresh = svc.cloud_cfg.clone();
                                                    let room_refresh = room_id.clone();
                                                    let play_along = play_listen_cb.clone();
                                                    let cur_yt_wp = current_track().filter(|t| t.source == TrackSource::YouTube);
                                                    let svc_wp = svc.clone();
                                                    let dname_wp = profile_name();
                                                    let room_wp = room_id.clone();
                                                    let svc_inv_join = svc.clone();
                                                    rsx! {
                                                        div {
                                                            class: "spyjam-dm-header",
                                                            div {
                                                                style: "display:flex;align-items:center;gap:10px;min-width:0;",
                                                                button {
                                                                    class: "ghost-icon-btn",
                                                                    title: if vi { "Quay lại danh sách bạn bè" } else { "Back to Friends" },
                                                                    onclick: move |_| active_dm_user.set(None),
                                                                    SvgIcon { path_html: ICON_CHEVRON_LEFT, size: 16 }
                                                                }
                                                                div {
                                                                    class: "spyjam-avatar-wrap",
                                                                    if let Some(ref av) = partner.avatar.as_ref().filter(|s| !s.is_empty()) {
                                                                        img { src: "{av}" }
                                                                    } else {
                                                                        span { "{partner_init}" }
                                                                    }
                                                                    span { class: if is_on { "spyjam-status-dot online" } else { "spyjam-status-dot" } }
                                                                }
                                                                div {
                                                                    style: "min-width:0;",
                                                                    div {
                                                                        style: "display:flex;align-items:center;gap:6px;",
                                                                        span { style: "font-size:13px;font-weight:700;", "{partner_disp}" }
                                                                        span { style: "font-size:11px;color:var(--text-muted);", "@{partner.username}" }
                                                                    }
                                                                    div {
                                                                        style: "font-size:11px;color:var(--text-muted);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;",
                                                                        {if is_in_dm_call {
                                                                            if dm_call_connected() {
                                                                                if vi { "🔊 Đang trong cuộc gọi thoại".to_string() } else { "🔊 Voice call connected".to_string() }
                                                                            } else {
                                                                                if vi { "📞 Đang gọi • Đang đổ chuông...".to_string() } else { "📞 Calling • Ringing...".to_string() }
                                                                            }
                                                                        } else if let Some(ref tr) = listening_opt {
                                                                            format!("Đang nghe • {tr}")
                                                                        } else if is_on {
                                                                            if vi { "Đang trực tuyến".to_string() } else { "Online".to_string() }
                                                                        } else {
                                                                            if vi { "Ngoại tuyến".to_string() } else { "Offline".to_string() }
                                                                        }}
                                                                    }
                                                                }
                                                            }
                                                            div {
                                                                style: "display:flex;align-items:center;gap:8px;flex-shrink:0;",
                                                                if let Some(ref tr_q) = listening_opt {
                                                                    {
                                                                        let q_str = tr_q.clone();
                                                                        let pid_follow = partner.id.clone();
                                                                        let peer_snap = peer_live.clone();
                                                                        rsx! {
                                                                            button {
                                                                                class: "spyjam-listen-btn",
                                                                                onclick: move |_| {
                                                                                    listening_along_peer_id.set(Some(pid_follow.clone()));
                                                                                    let mut pl = play_along.clone();
                                                                                    if let Some(ref po) = peer_snap {
                                                                                        if let Some(ref lt) = po.listening_track {
                                                                                            if let Some(tr) = parse_track_from_peer_value(lt) {
                                                                                                let seek_s = compute_live_seek_secs(po.listening_progress_secs, po.listening_updated_ms);
                                                                                                pl(tr);
                                                                                                if seek_s > 2.0 {
                                                                                                    spawn(async move {
                                                                                                        tokio::time::sleep(Duration::from_millis(900)).await;
                                                                                                        let _ = document::eval(&format!("window.__spytifyPlayer && window.__spytifyPlayer.seek({seek_s});"));
                                                                                                    });
                                                                                                }
                                                                                                return;
                                                                                            }
                                                                                        }
                                                                                    }
                                                                                    let query = q_str.clone();
                                                                                    spawn(async move {
                                                                                        if let Ok(resolved) = ferrum::bot_engine::resolve_play_query(&query).await {
                                                                                            pl(Track {
                                                                                                id: format!("yt_{}", resolved.video_id),
                                                                                                title: resolved.title,
                                                                                                artist: resolved.artist,
                                                                                                album: "Nghe cùng".to_string(),
                                                                                                duration_secs: resolved.duration_secs.unwrap_or(0),
                                                                                                path_or_url: resolved.video_id,
                                                                                                cover_art: resolved.thumbnail,
                                                                                                source: TrackSource::YouTube,
                                                                                                file_size_bytes: None,
                                                                                            });
                                                                                        }
                                                                                    });
                                                                                },
                                                                                {if vi { "Nghe cùng" } else { "Listen Along" }}
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                                if let Some(ref yt_tr) = cur_yt_wp {
                                                                    {
                                                                        let ytr = yt_tr.clone();
                                                                        let swp = svc_wp.clone();
                                                                        let dn = dname_wp.clone();
                                                                        let rw = room_wp.clone();
                                                                        rsx! {
                                                                            button {
                                                                                class: "spyjam-listen-btn",
                                                                                title: if vi { "Xem MV cùng trong cuộc trò chuyện" } else { "Start MV Watch Party" },
                                                                                onclick: move |_| {
                                                                                    let wp = WatchPartyState {
                                                                                        room_id: rw.clone(),
                                                                                        video_id: ytr.path_or_url.clone(),
                                                                                        title: ytr.title.clone(),
                                                                                        host_name: dn.clone(),
                                                                                        is_playing: is_playing(),
                                                                                        position_secs: current_time(),
                                                                                        updated_ms: now_millis(),
                                                                                    };
                                                                                    active_watch_party.set(Some(wp.clone()));
                                                                                    show_mv_pip.set(true);
                                                                                    let _ = document::eval("window.__spytifyPlayer && window.__spytifyPlayer.setMvVisible(true);");
                                                                                    if let Some(ref rt) = swp.rt_handle {
                                                                                        rt.send_watch_party_sync("dm_private".to_string(), wp);
                                                                                    }
                                                                                },
                                                                                SvgIcon { path_html: ICON_TV, size: 13 }
                                                                                span { style: "margin-left:5px;", {if vi { "Xem MV cùng" } else { "Watch Party" }} }
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                                if is_in_dm_call {
                                                                    button {
                                                                        class: "spyjam-call-btn danger",
                                                                        onclick: {
                                                                            let rt_end = svc.rt_handle.clone();
                                                                            let pid_end = partner.id.clone();
                                                                            let cid_end = dm_voice_id.clone();
                                                                            let dn_end = profile_name();
                                                                            move |_| {
                                                                                let _ = document::eval("window.__spytifyVoice && (window.__spytifyVoice.stopRingtone(), window.__spytifyVoice.leave());");
                                                                                if let Some(ref rt) = rt_end {
                                                                                    if !dm_call_connected() {
                                                                                        rt.send_call_cancel(pid_end.clone(), cid_end.clone(), dn_end.clone());
                                                                                    }
                                                                                    rt.leave_voice("dm_private".to_string());
                                                                                }
                                                                                active_voice.set(None);
                                                                                dm_call_connected.set(false);
                                                                                outgoing_call_target.set(None);
                                                                                voice_muted.set(false);
                                                                            }
                                                                        },
                                                                        SvgIcon { path_html: ICON_PHONE_OFF, size: 13 }
                                                                        span { {if vi { "Kết thúc gọi" } else { "End Call" }} }
                                                                    }
                                                                } else {
                                                                    button {
                                                                        class: "spyjam-call-btn",
                                                                        onclick: {
                                                                            let s = svc_dm_call.clone();
                                                                            let cid = dm_voice_id.clone();
                                                                            let rid = room_id.clone();
                                                                            let pid = partner.id.clone();
                                                                            let pd = partner_disp.clone();
                                                                            let dname_now = profile_name();
                                                                            move |_| {
                                                                                let lk_room = format!("spytify_{cid}");
                                                                                active_voice.set(Some(("dm_private".to_string(), cid.clone(), pd.clone())));
                                                                                dm_call_connected.set(false);
                                                                                outgoing_call_target.set(Some((pid.clone(), cid.clone())));
                                                                                let _ = document::eval("window.__spytifyVoice && window.__spytifyVoice.startRingtone('outgoing');");
                                                                                if let Some(ref rt) = s.rt_handle {
                                                                                    rt.send_call_invite(CallInvite {
                                                                                        call_id: format!("dm_call_{}_{}", rid, now_millis()),
                                                                                        is_dm_call: true,
                                                                                        room_id: rid.clone(),
                                                                                        from_user_id: s.user_id.clone(),
                                                                                        from_user_name: dname_now.clone(),
                                                                                        target_user_id: pid.clone(),
                                                                                        server_id: "dm_private".to_string(),
                                                                                        server_name: "Cuộc gọi riêng 1-1".to_string(),
                                                                                        channel_id: cid.clone(),
                                                                                        channel_name: "Cuộc gọi thoại riêng".to_string(),
                                                                                    });
                                                                                }
                                                                                if s.cloud_cfg.is_livekit_ready() {
                                                                                    if let Ok(tok) = create_livekit_token(
                                                                                        &s.cloud_cfg.livekit_api_key,
                                                                                        &s.cloud_cfg.livekit_api_secret,
                                                                                        &lk_room,
                                                                                        &s.user_id,
                                                                                        &dname_now,
                                                                                        3600,
                                                                                    ) {
                                                                                        join_livekit_voice_js(&s.cloud_cfg.livekit_url, &tok, &lk_room, !voice_muted() && !voice_deafened());
                                                                                    }
                                                                                }
                                                                            }
                                                                        },
                                                                        SvgIcon { path_html: ICON_PHONE_CALL, size: 13 }
                                                                        span { {if vi { "Gọi thoại" } else { "Voice Call" }} }
                                                                    }
                                                                }
                                                                button {
                                                                    class: "ghost-icon-btn",
                                                                    title: if vi { "Làm mới đoạn chat" } else { "Refresh DM" },
                                                                    onclick: move |_| {
                                                                        let c = cfg_refresh.clone();
                                                                        let r = room_refresh.clone();
                                                                        spawn(async move {
                                                                            if let Ok(rows) = fetch_dm_messages(c, r, 60).await {
                                                                                dm_messages.set(rows);
                                                                            }
                                                                        });
                                                                    },
                                                                    SvgIcon { path_html: ICON_REFRESH, size: 14 }
                                                                }
                                                            }
                                                        }

                                                        if is_in_dm_call {
                                                            {
                                                                let self_speaking = speakers_now.contains(&svc.user_id);
                                                                let partner_speaking = speakers_now.contains(&partner.id);
                                                                let self_av_cls = if self_speaking { "dm-call-avatar speaking" } else { "dm-call-avatar" };
                                                                let part_av_cls = if partner_speaking { "dm-call-avatar speaking" } else { "dm-call-avatar" };
                                                                let my_disp_dm = profile_name();
                                                                let my_init_dm = my_disp_dm.chars().next().unwrap_or('S').to_uppercase().to_string();
                                                                let mic_dm_cls = if voice_muted() { "voice-ctrl-btn danger" } else { "voice-ctrl-btn" };
                                                                let deaf_dm_cls = if voice_deafened() { "voice-ctrl-btn danger" } else { "voice-ctrl-btn" };
                                                                let scr_dm_cls = if voice_screen_sharing() { "voice-ctrl-btn active-white" } else { "voice-ctrl-btn" };
                                                                let wp_dm_cls = if active_watch_party().is_some() { "voice-ctrl-btn active-white" } else { "voice-ctrl-btn" };
                                                                let cur_yt_dm = cur_yt_wp.clone();
                                                                let swp_dm = svc_wp.clone();
                                                                let rw_dm = room_wp.clone();
                                                                let dn_dm = dname_wp.clone();
                                                                let rt_dm_mic = svc.rt_handle.clone();
                                                                let rt_dm_deaf = svc.rt_handle.clone();
                                                                let rt_dm_end = svc.rt_handle.clone();
                                                                let pid_dm_end = partner.id.clone();
                                                                let cid_dm_end = dm_voice_id.clone();
                                                                let dn_dm_end = profile_name();
                                                                let call_state_txt = if dm_call_connected() || voice_lk_connected() {
                                                                    if vi { "Đã kết nối âm thanh" } else { "Audio connected" }
                                                                } else {
                                                                    if vi { "Đang đổ chuông..." } else { "Ringing..." }
                                                                };
                                                                rsx! {
                                                                    div {
                                                                        class: "dm-call-stage",
                                                                        div {
                                                                            class: "dm-call-avatars",
                                                                            div {
                                                                                class: "dm-call-card",
                                                                                div {
                                                                                    style: "position:relative;",
                                                                                    div {
                                                                                        class: "{self_av_cls}",
                                                                                        if let Some(ref av_s) = effective_avatar_src {
                                                                                            img { src: "{av_s}" }
                                                                                        } else {
                                                                                            span { "{my_init_dm}" }
                                                                                        }
                                                                                    }
                                                                                    if voice_muted() {
                                                                                        span {
                                                                                            class: "voice-tile-muted-badge",
                                                                                            SvgIcon { path_html: ICON_MIC_OFF, size: 11 }
                                                                                        }
                                                                                    }
                                                                                }
                                                                                span { style: "font-size:12px;font-weight:700;color:var(--text-primary);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;max-width:100%;",
                                                                                    {if vi { format!("{my_disp_dm} (Bạn)") } else { format!("{my_disp_dm} (You)") }}
                                                                                }
                                                                            }
                                                                            div {
                                                                                class: "dm-call-card",
                                                                                div {
                                                                                    class: "{part_av_cls}",
                                                                                    if let Some(ref av_p) = partner.avatar.as_ref().filter(|s| !s.is_empty()) {
                                                                                        img { src: "{av_p}" }
                                                                                    } else {
                                                                                        span { "{partner_init}" }
                                                                                    }
                                                                                    span { class: if is_on { "spyjam-status-dot online" } else { "spyjam-status-dot" } }
                                                                                }
                                                                                span { style: "font-size:12px;font-weight:700;color:var(--text-primary);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;max-width:100%;", "{partner_disp}" }
                                                                                span { style: "font-size:10.5px;color:#34d399;font-weight:600;", "{call_state_txt}" }
                                                                            }
                                                                        }
                                                                        div {
                                                                            class: "dm-call-controls",
                                                                            button {
                                                                                class: "{mic_dm_cls}",
                                                                                title: "{mic_btn_lbl}",
                                                                                onclick: move |_| {
                                                                                    let next = !voice_muted();
                                                                                    voice_muted.set(next);
                                                                                    let _ = document::eval(&format!("window.__spytifyVoice && window.__spytifyVoice.setMuted({next});"));
                                                                                    if let (Some((sid, cid, _)), Some(ref r)) = (active_voice(), &rt_dm_mic) {
                                                                                        r.set_voice_state(sid, cid, next);
                                                                                    }
                                                                                },
                                                                                SvgIcon { path_html: if voice_muted() { ICON_MIC_OFF } else { ICON_MIC }, size: 17 }
                                                                            }
                                                                            button {
                                                                                class: "{deaf_dm_cls}",
                                                                                title: "{deaf_btn_lbl}",
                                                                                onclick: move |_| {
                                                                                    let next = !voice_deafened();
                                                                                    voice_deafened.set(next);
                                                                                    if next { voice_muted.set(true); }
                                                                                    let _ = document::eval(&format!("window.__spytifyVoice && window.__spytifyVoice.setDeafened({next});"));
                                                                                    if let (Some((sid, cid, _)), Some(ref r)) = (active_voice(), &rt_dm_deaf) {
                                                                                        r.set_voice_state(sid, cid, voice_muted());
                                                                                    }
                                                                                },
                                                                                SvgIcon { path_html: if voice_deafened() { ICON_HEADPHONES_OFF } else { ICON_HEADPHONES }, size: 17 }
                                                                            }
                                                                            button {
                                                                                class: "{scr_dm_cls}",
                                                                                title: if vi { "Chia sẻ màn hình" } else { "Share Screen" },
                                                                                onclick: move |_| {
                                                                                    let want = !voice_screen_sharing();
                                                                                    let fps = voice_screen_fps();
                                                                                    let _ = document::eval(&format!("window.__spytifyVoice && window.__spytifyVoice.setScreenShare({want}, {fps});"));
                                                                                },
                                                                                SvgIcon { path_html: ICON_MONITOR, size: 17 }
                                                                            }
                                                                            button {
                                                                                class: "{wp_dm_cls}",
                                                                                title: if vi { "Xem MV cùng (Watch Party)" } else { "Watch Party" },
                                                                                onclick: move |_| {
                                                                                    if active_watch_party().is_some() {
                                                                                        active_watch_party.set(None);
                                                                                        show_mv_pip.set(false);
                                                                                        let _ = document::eval("window.__spytifyPlayer && window.__spytifyPlayer.setMvVisible(false);");
                                                                                    } else if let Some(ref yt_tr) = cur_yt_dm {
                                                                                        let wp = WatchPartyState {
                                                                                            room_id: rw_dm.clone(),
                                                                                            video_id: yt_tr.path_or_url.clone(),
                                                                                            title: yt_tr.title.clone(),
                                                                                            host_name: dn_dm.clone(),
                                                                                            is_playing: is_playing(),
                                                                                            position_secs: current_time(),
                                                                                            updated_ms: now_millis(),
                                                                                        };
                                                                                        active_watch_party.set(Some(wp.clone()));
                                                                                        show_mv_pip.set(true);
                                                                                        let _ = document::eval("window.__spytifyPlayer && window.__spytifyPlayer.setMvVisible(true);");
                                                                                        if let Some(ref rt) = swp_dm.rt_handle {
                                                                                            rt.send_watch_party_sync("dm_private".to_string(), wp);
                                                                                        }
                                                                                    } else {
                                                                                        spyjam_notice.set(if vi {
                                                                                            "Vui lòng phát một bài YouTube trước để mở Watch Party.".to_string()
                                                                                        } else {
                                                                                            "Play a YouTube track first to start Watch Party.".to_string()
                                                                                        });
                                                                                    }
                                                                                },
                                                                                SvgIcon { path_html: ICON_TV, size: 17 }
                                                                            }
                                                                            button {
                                                                                class: "voice-ctrl-btn",
                                                                                title: if vi { "Cài đặt Mic & Loa" } else { "Audio Settings" },
                                                                                onclick: move |_| show_eq_modal.set(true),
                                                                                SvgIcon { path_html: ICON_SLIDERS, size: 17 }
                                                                            }
                                                                            button {
                                                                                class: "voice-ctrl-btn danger",
                                                                                title: if vi { "Ngắt cuộc gọi" } else { "Disconnect" },
                                                                                onclick: move |_| {
                                                                                    let _ = document::eval("window.__spytifyVoice && (window.__spytifyVoice.stopRingtone(), window.__spytifyVoice.leave());");
                                                                                    if let Some(ref rt) = rt_dm_end {
                                                                                        if !dm_call_connected() {
                                                                                            rt.send_call_cancel(pid_dm_end.clone(), cid_dm_end.clone(), dn_dm_end.clone());
                                                                                        }
                                                                                        rt.leave_voice("dm_private".to_string());
                                                                                    }
                                                                                    active_voice.set(None);
                                                                                    dm_call_connected.set(false);
                                                                                    outgoing_call_target.set(None);
                                                                                    voice_muted.set(false);
                                                                                    voice_deafened.set(false);
                                                                                    voice_screen_sharing.set(false);
                                                                                    voice_remote_screen.set(String::new());
                                                                                },
                                                                                SvgIcon { path_html: ICON_PHONE_OFF, size: 17 }
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                        }

                                                        div {
                                                            class: "spyjam-messages",
                                                            if dm_messages().is_empty() {
                                                                p { style: "color:var(--text-muted);font-size:12px;",
                                                                    {if vi { format!("Bắt đầu trò chuyện riêng với {partner_disp}.") } else { format!("Start a direct message with {partner_disp}.") }}
                                                                }
                                                            }
                                                            for dm in dm_messages().iter() {
                                                                {
                                                                    let is_me = dm.sender_id == svc.user_id;
                                                                    let s_name = if dm.sender_display_name.is_empty() {
                                                                        if is_me { profile_name() } else { dm.sender_username.clone() }
                                                                    } else {
                                                                        dm.sender_display_name.clone()
                                                                    };
                                                                    let init_c = s_name.chars().next().unwrap_or('S').to_uppercase().to_string();
                                                                    let invite_card = extract_server_invite_from_dm(&dm.content);
                                                                    let sj_cfg = svc_inv_join.cloud_cfg.clone();
                                                                    let sj_uid = svc_inv_join.user_id.clone();
                                                                    let sj_rt = svc_inv_join.rt_handle.clone();
                                                                    rsx! {
                                                                        div {
                                                                            key: "{dm.id}",
                                                                            class: "spyjam-msg-row",
                                                                            div {
                                                                                class: "spyjam-avatar-wrap",
                                                                                style: "width:30px;height:30px;font-size:10px;",
                                                                                span { "{init_c}" }
                                                                            }
                                                                            div {
                                                                                style: "min-width:0;flex:1;",
                                                                                div {
                                                                                    class: "spyjam-msg-head",
                                                                                    span { style: if is_me { "font-weight:700;color:var(--accent);" } else { "font-weight:700;color:#fff;" }, "{s_name}" }
                                                                                    span { style: "font-size:10px;color:var(--text-muted);", "@{dm.sender_username}" }
                                                                                }
                                                                                if !dm.content.is_empty() {
                                                                                    p { style: "color:#d4d4d8;font-size:12.5px;margin-top:2px;", "{dm.content}" }
                                                                                }
                                                                                if let Some(ref img_u) = dm.image_url.as_ref().filter(|s| !s.is_empty()) {
                                                                                    {
                                                                                        let lb_u = (*img_u).clone();
                                                                                        rsx! {
                                                                                            img {
                                                                                                class: "chat-msg-img",
                                                                                                src: "{lb_u}",
                                                                                                onclick: move |_| lightbox_image_url.set(Some(lb_u.clone())),
                                                                                            }
                                                                                        }
                                                                                    }
                                                                                }
                                                                                if let Some((inv_sid, inv_sname)) = invite_card {
                                                                                    div {
                                                                                        class: "spyjam-invite-card",
                                                                                        div {
                                                                                            style: "min-width:0;",
                                                                                            div { style: "font-size:10px;font-weight:700;color:#10b981;letter-spacing:0.05em;", {if vi { "LỜI MỜI THAM GIA MÁY CHỦ" } else { "SERVER INVITATION" }} }
                                                                                            div { style: "font-size:13px;font-weight:700;color:#fff;margin-top:2px;", "{inv_sname}" }
                                                                                        }
                                                                                        button {
                                                                                            class: "spyjam-join-btn",
                                                                                            onclick: move |_| {
                                                                                                let mut found_srv = None;
                                                                                                {
                                                                                                    let mut list = spyjam_servers.write();
                                                                                                    if let Some(s) = list.iter_mut().find(|s| s.id == inv_sid) {
                                                                                                        if !s.member_ids.contains(&sj_uid) {
                                                                                                            s.member_ids.push(sj_uid.clone());
                                                                                                        }
                                                                                                        found_srv = Some(s.clone());
                                                                                                    }
                                                                                                }
                                                                                                let cid = found_srv.as_ref().and_then(|s| s.channels.first().map(|c| c.id.clone()));
                                                                                                spyjam_friends_mode.set(false);
                                                                                                selected_server_id.set(Some(inv_sid.clone()));
                                                                                                selected_channel_id.set(cid.clone());
                                                                                                incoming_server_invites.write().retain(|x| x.server_id != inv_sid);
                                                                                                if let Some(ref rt) = sj_rt {
                                                                                                    rt.set_active_server(inv_sid.clone());
                                                                                                }
                                                                                                let c = sj_cfg.clone();
                                                                                                let sid_c = inv_sid.clone();
                                                                                                let uid_c = sj_uid.clone();
                                                                                                spawn(async move {
                                                                                                    if let Some(fs) = found_srv {
                                                                                                        let _ = update_cloud_server(c.clone(), &fs).await;
                                                                                                    }
                                                                                                    let _ = remove_cloud_server_invite(c.clone(), sid_c.clone(), uid_c).await;
                                                                                                    if let Some(ch_id) = cid {
                                                                                                        if let Ok((_, _, msgs)) = fetch_channel_messages(c, sid_c, ch_id, 50).await {
                                                                                                            spyjam_messages.set(msgs);
                                                                                                        }
                                                                                                    }
                                                                                                });
                                                                                            },
                                                                                            {if vi { "Tham gia" } else { "Join" }}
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
                                                            class: "spyjam-chat-input-bar",
                                                            if let Some(ref dm_img_prev) = pending_dm_image() {
                                                                div {
                                                                    class: "chat-pending-img-bar",
                                                                    img { src: "{dm_img_prev}" }
                                                                    div {
                                                                        style: "min-width:0;flex:1;font-size:12px;color:var(--text-secondary);",
                                                                        {if vi { "Ảnh đính kèm sẵn sàng gửi (Ctrl+V)" } else { "Image ready to send" }}
                                                                    }
                                                                    button {
                                                                        class: "ghost-icon-btn",
                                                                        onclick: move |_| pending_dm_image.set(None),
                                                                        SvgIcon { path_html: ICON_CLOSE, size: 14 }
                                                                    }
                                                                }
                                                            }
                                                            div {
                                                                class: "spyjam-input-pill",
                                                                button {
                                                                    class: "ghost-icon-btn",
                                                                    style: "width:28px;height:28px;flex-shrink:0;",
                                                                    title: if vi { "Gửi ảnh (hoặc Ctrl+V để dán)" } else { "Attach image (or Ctrl+V)" },
                                                                    onclick: move |_| {
                                                                        let _ = document::eval("window.__spytifyPlayer && window.__spytifyPlayer.pickChatImage('dm');");
                                                                    },
                                                                    SvgIcon { path_html: ICON_IMAGE, size: 15 }
                                                                }
                                                                input {
                                                                    "data-chat-paste": "dm",
                                                                    placeholder: format!("Nhắn riêng hoặc Ctrl+V dán ảnh cho @{}...", partner.username),
                                                                    value: "{dm_draft()}",
                                                                    oninput: move |e| dm_draft.set(e.value()),
                                                                    onkeydown: {
                                                                        let s = svc_dm.clone();
                                                                        let pid = partner.id.clone();
                                                                        let dname = profile_name();
                                                                        move |e: KeyboardEvent| {
                                                                            if e.key() == Key::Enter {
                                                                                let txt = dm_draft().trim().to_string();
                                                                                let img_opt = pending_dm_image();
                                                                                if txt.is_empty() && img_opt.is_none() { return; }
                                                                                dm_draft.set(String::new());
                                                                                pending_dm_image.set(None);
                                                                                let r_id = dm_room_id(&s.user_id, &pid);
                                                                                let msg = SpyJamDmMessage {
                                                                                    id: format!("dm_{}", &Uuid::new_v4().simple().to_string()[..12]),
                                                                                    room_id: r_id.clone(),
                                                                                    sender_id: s.user_id.clone(),
                                                                                    receiver_id: pid.clone(),
                                                                                    sender_username: s.username.clone(),
                                                                                    sender_display_name: dname.clone(),
                                                                                    content: txt,
                                                                                    image_url: img_opt,
                                                                                    created_at: String::new(),
                                                                                };
                                                                                save_dm_local(&s.db, &msg);
                                                                                dm_messages.write().push(msg.clone());
                                                                                if let Some(ref rt) = s.rt_handle {
                                                                                    rt.send_dm_notify(r_id, pid.clone(), msg.clone());
                                                                                }
                                                                                let cfg = s.cloud_cfg.clone();
                                                                                spawn(async move {
                                                                                    let _ = post_dm_message(cfg, &msg).await;
                                                                                });
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                                button {
                                                                    class: "spyjam-send-btn",
                                                                    onclick: {
                                                                        let s = svc_dm.clone();
                                                                        let pid = partner.id.clone();
                                                                        let dname = profile_name();
                                                                        move |_| {
                                                                            let txt = dm_draft().trim().to_string();
                                                                            let img_opt = pending_dm_image();
                                                                            if txt.is_empty() && img_opt.is_none() { return; }
                                                                            dm_draft.set(String::new());
                                                                            pending_dm_image.set(None);
                                                                            let r_id = dm_room_id(&s.user_id, &pid);
                                                                            let msg = SpyJamDmMessage {
                                                                                id: format!("dm_{}", &Uuid::new_v4().simple().to_string()[..12]),
                                                                                room_id: r_id.clone(),
                                                                                sender_id: s.user_id.clone(),
                                                                                receiver_id: pid.clone(),
                                                                                sender_username: s.username.clone(),
                                                                                sender_display_name: dname.clone(),
                                                                                content: txt,
                                                                                image_url: img_opt,
                                                                                created_at: String::new(),
                                                                            };
                                                                            save_dm_local(&s.db, &msg);
                                                                            dm_messages.write().push(msg.clone());
                                                                            if let Some(ref rt) = s.rt_handle {
                                                                                rt.send_dm_notify(r_id, pid.clone(), msg.clone());
                                                                            }
                                                                            let cfg = s.cloud_cfg.clone();
                                                                            spawn(async move {
                                                                                let _ = post_dm_message(cfg, &msg).await;
                                                                            });
                                                                        }
                                                                    },
                                                                    SvgIcon { path_html: ICON_SEND, size: 14 }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            } else {
                                                // Friends Directory Main View
                                                div {
                                                    class: "spyjam-dm-header",
                                                    div {
                                                        style: "display:flex;align-items:center;gap:8px;font-weight:700;font-size:13px;",
                                                        SvgIcon { path_html: ICON_USERS, size: 15 }
                                                        span {
                                                            {match spyjam_friends_tab().as_str() {
                                                                "online" => if vi { format!("Bạn bè trực tuyến · {online_count}") } else { format!("Online · {online_count}") },
                                                                "following" => if vi { format!("Đang theo dõi · {follow_count}") } else { format!("Following · {follow_count}") },
                                                                "add" => if vi { "Thêm bạn mới".to_string() } else { "Add Friend".to_string() },
                                                                _ => if vi { format!("Tất cả bạn bè · {all_count}") } else { format!("All Friends · {all_count}") },
                                                            }}
                                                        }
                                                    }
                                                    if spyjam_friends_tab() != "add" {
                                                        div {
                                                            class: "settings-search-box",
                                                            style: "width:230px;",
                                                            span { style: "position:absolute;left:10px;color:#71717a;display:flex;pointer-events:none;", SvgIcon { path_html: ICON_SEARCH, size: 13 } }
                                                            input {
                                                                class: "settings-search-input",
                                                                placeholder: if vi { "Tìm tên hoặc @username..." } else { "Search name or @username..." },
                                                                value: "{spyjam_friend_search()}",
                                                                oninput: move |e| spyjam_friend_search.set(e.value()),
                                                            }
                                                        }
                                                    }
                                                }
                                                div {
                                                    style: "flex:1;overflow-y:auto;padding:18px 22px;display:flex;flex-direction:column;gap:12px;",
                                                    if spyjam_friends_tab() == "add" {
                                                        {
                                                            let svc_add = svc.clone();
                                                            let dname_add = profile_name();
                                                            let candidates = merged_peers.clone();
                                                            let mut send_req = move || {
                                                                let raw = add_friend_input().trim().trim_start_matches('@').to_lowercase();
                                                                if raw.is_empty() { return; }
                                                                if raw == svc_add.username.to_lowercase() {
                                                                    add_friend_feedback.set(Some((false, if vi { "Bạn không thể tự kết bạn với chính mình!".to_string() } else { "You cannot add yourself!".to_string() })));
                                                                    return;
                                                                }
                                                                if let Some((target, _, _)) = candidates.iter().find(|(p, _, _)| p.username.to_lowercase() == raw) {
                                                                    let tid = target.id.clone();
                                                                    let tdisp = if target.display_name.is_empty() { target.username.clone() } else { target.display_name.clone() };
                                                                    following_ids.write().insert(tid.clone());
                                                                    add_friend_input.set(String::new());
                                                                    let is_mutual = incoming_followers().iter().any(|e| e.follower_id == tid);
                                                                    add_friend_feedback.set(Some((true, if is_mutual {
                                                                        format!("Hai bạn đã theo dõi lẫn nhau và trở thành bạn bè với {tdisp}!")
                                                                    } else {
                                                                        format!("Đã gửi lời mời kết bạn tới @{}!", target.username)
                                                                    })));
                                                                    let cfg = svc_add.cloud_cfg.clone();
                                                                    let my_id = svc_add.user_id.clone();
                                                                    let my_u = svc_add.username.clone();
                                                                    let my_d = dname_add.clone();
                                                                    spawn(async move {
                                                                        let _ = push_cloud_follow(cfg, my_id, my_u, my_d, tid).await;
                                                                    });
                                                                } else {
                                                                    add_friend_feedback.set(Some((false, format!("Không tìm thấy người dùng @{raw} trên hệ thống Spytify!"))));
                                                                }
                                                            };
                                                            let mut send_req_btn = send_req.clone();
                                                            let pending_fols: Vec<CloudFollowEdge> = incoming_followers()
                                                                .into_iter()
                                                                .filter(|e| !follow_set.contains(&e.follower_id))
                                                                .collect();
                                                            rsx! {
                                                                div {
                                                                    class: "add-friend-box",
                                                                    h4 { style: "font-size:14px;font-weight:700;", {if vi { "THÊM BẠN BÈ" } else { "ADD FRIEND" }} }
                                                                    p { style: "font-size:12px;color:var(--text-muted);", {if vi { "Bạn có thể thêm bạn bè bằng @username Spytify của họ." } else { "You can add friends with their Spytify @username." }} }
                                                                    div {
                                                                        style: "display:flex;gap:8px;",
                                                                        input {
                                                                            class: "plain-input",
                                                                            placeholder: if vi { "Nhập @username (ví dụ: minhtriet)..." } else { "Enter @username..." },
                                                                            value: "{add_friend_input()}",
                                                                            oninput: move |e| add_friend_input.set(e.value()),
                                                                            onkeydown: move |e: KeyboardEvent| {
                                                                                if e.key() == Key::Enter { send_req(); }
                                                                            }
                                                                        }
                                                                        button {
                                                                            class: "spyjam-call-btn",
                                                                            onclick: move |_| send_req_btn(),
                                                                            SvgIcon { path_html: ICON_USER_PLUS, size: 13 }
                                                                            span { {if vi { "Gửi lời mời" } else { "Send Request" }} }
                                                                        }
                                                                    }
                                                                    if let Some((ok, msg)) = add_friend_feedback() {
                                                                        div {
                                                                            style: if ok { "font-size:12px;color:var(--emerald);" } else { "font-size:12px;color:#fb7185;" },
                                                                            "{msg}"
                                                                        }
                                                                    }
                                                                }

                                                                if !pending_fols.is_empty() {
                                                                    div { class: "nav-group-row", style: "padding-top:6px;", {if vi { "LỜI MỜI KẾT BẠN ĐANG CHỜ" } else { "INCOMING FRIEND REQUESTS" }} }
                                                                    for req in pending_fols.iter() {
                                                                        {
                                                                            let fid = req.follower_id.clone();
                                                                            let cfg_acc = svc.cloud_cfg.clone();
                                                                            let my_id = svc.user_id.clone();
                                                                            let my_u = svc.username.clone();
                                                                            let my_d = profile_name();
                                                                            rsx! {
                                                                                div {
                                                                                    key: "freq_{req.follower_id}",
                                                                                    class: "spyjam-friend-card",
                                                                                    div {
                                                                                        div { style: "font-size:13px;font-weight:700;", "{req.follower_display_name}" }
                                                                                        div { style: "font-size:11px;color:var(--text-muted);", "@{req.follower_username}" }
                                                                                    }
                                                                                    button {
                                                                                        class: "spyjam-join-btn",
                                                                                        onclick: move |_| {
                                                                                            following_ids.write().insert(fid.clone());
                                                                                            let c = cfg_acc.clone();
                                                                                            let mid = my_id.clone();
                                                                                            let mu = my_u.clone();
                                                                                            let md = my_d.clone();
                                                                                            let f_c = fid.clone();
                                                                                            spawn(async move {
                                                                                                let _ = push_cloud_follow(c, mid, mu, md, f_c).await;
                                                                                            });
                                                                                        },
                                                                                        {if vi { "Đồng ý" } else { "Accept" }}
                                                                                    }
                                                                                }
                                                                            }
                                                                        }
                                                                    }
                                                                }

                                                                if !incoming_server_invites().is_empty() {
                                                                    div { class: "nav-group-row", style: "padding-top:6px;", {if vi { "LỜI MỜI VÀO MÁY CHỦ" } else { "SERVER INVITES" }} }
                                                                    for inv in incoming_server_invites().iter() {
                                                                        {
                                                                            let sid_j = inv.server_id.clone();
                                                                            let sid_d = inv.server_id.clone();
                                                                            let cfg_j = svc.cloud_cfg.clone();
                                                                            let cfg_d = svc.cloud_cfg.clone();
                                                                            let uid_j = svc.user_id.clone();
                                                                            let uid_d = svc.user_id.clone();
                                                                            let rt_j = svc.rt_handle.clone();
                                                                            rsx! {
                                                                                div {
                                                                                    key: "sinv_{inv.server_id}",
                                                                                    class: "spyjam-friend-card",
                                                                                    div {
                                                                                        div { style: "font-size:13px;font-weight:700;", "{inv.server_name}" }
                                                                                        div { style: "font-size:11px;color:var(--text-muted);", {format!("Từ {} (@{})", inv.inviter_display_name, inv.inviter_username)} }
                                                                                    }
                                                                                    div {
                                                                                        style: "display:flex;gap:8px;",
                                                                                        button {
                                                                                            class: "settings-btn-sec",
                                                                                            onclick: move |_| {
                                                                                                incoming_server_invites.write().retain(|x| x.server_id != sid_d);
                                                                                                let c = cfg_d.clone();
                                                                                                let s = sid_d.clone();
                                                                                                let u = uid_d.clone();
                                                                                                spawn(async move { let _ = remove_cloud_server_invite(c, s, u).await; });
                                                                                            },
                                                                                            {if vi { "Bỏ qua" } else { "Ignore" }}
                                                                                        }
                                                                                        button {
                                                                                            class: "spyjam-join-btn",
                                                                                            onclick: move |_| {
                                                                                                let mut found = None;
                                                                                                {
                                                                                                    let mut list = spyjam_servers.write();
                                                                                                    if let Some(s) = list.iter_mut().find(|s| s.id == sid_j) {
                                                                                                        if !s.member_ids.contains(&uid_j) {
                                                                                                            s.member_ids.push(uid_j.clone());
                                                                                                        }
                                                                                                        found = Some(s.clone());
                                                                                                    }
                                                                                                }
                                                                                                let cid = found.as_ref().and_then(|s| s.channels.first().map(|c| c.id.clone()));
                                                                                                spyjam_friends_mode.set(false);
                                                                                                selected_server_id.set(Some(sid_j.clone()));
                                                                                                selected_channel_id.set(cid);
                                                                                                incoming_server_invites.write().retain(|x| x.server_id != sid_j);
                                                                                                if let Some(ref rt) = rt_j {
                                                                                                    rt.set_active_server(sid_j.clone());
                                                                                                }
                                                                                                let c = cfg_j.clone();
                                                                                                let s = sid_j.clone();
                                                                                                let u = uid_j.clone();
                                                                                                spawn(async move {
                                                                                                    if let Some(fs) = found { let _ = update_cloud_server(c.clone(), &fs).await; }
                                                                                                    let _ = remove_cloud_server_invite(c, s, u).await;
                                                                                                });
                                                                                            },
                                                                                            {if vi { "Tham gia" } else { "Join" }}
                                                                                        }
                                                                                    }
                                                                                }
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    } else {
                                                        for (prof, is_on, listening_opt) in merged_peers.iter().filter(|(p, is_on, _)| {
                                                            let tab_ok = match spyjam_friends_tab().as_str() {
                                                                "online" => *is_on,
                                                                "following" => follow_set.contains(&p.id),
                                                                _ => true,
                                                            };
                                                            let q_ok = fq.is_empty()
                                                                || p.display_name.to_lowercase().contains(&fq)
                                                                || p.username.to_lowercase().contains(&fq);
                                                            tab_ok && q_ok
                                                        }) {
                                                            {
                                                                let p_msg = prof.clone();
                                                                let disp = if prof.display_name.is_empty() { prof.username.clone() } else { prof.display_name.clone() };
                                                                let init_c = disp.chars().next().unwrap_or('S').to_uppercase().to_string();
                                                                let sub_lbl = if let Some(ref tr) = listening_opt {
                                                                    format!("♪ {tr}")
                                                                } else if *is_on {
                                                                    if vi { "Đang trực tuyến".to_string() } else { "Online".to_string() }
                                                                } else {
                                                                    format!("@{}", prof.username)
                                                                };
                                                                let is_fol = follow_set.contains(&prof.id);
                                                                let fid = prof.id.clone();
                                                                let cfg = svc.cloud_cfg.clone();
                                                                let cfg_fol = svc.cloud_cfg.clone();
                                                                let my_id = svc.user_id.clone();
                                                                let my_id_fol = svc.user_id.clone();
                                                                let my_u_fol = svc.username.clone();
                                                                let my_d_fol = profile_name();
                                                                let db_card = svc.db.clone();
                                                                let peer_snap = peers_map.get(&prof.id).cloned();
                                                                let mut play_f_along = play_listen_cb.clone();
                                                                rsx! {
                                                                    div {
                                                                        key: "fcard_{prof.id}",
                                                                        class: "spyjam-friend-card",
                                                                        div {
                                                                            style: "display:flex;align-items:center;gap:12px;min-width:0;flex:1;",
                                                                            div {
                                                                                class: "spyjam-avatar-wrap",
                                                                                style: "width:38px;height:38px;",
                                                                                if let Some(ref av) = prof.avatar.as_ref().filter(|s| !s.is_empty()) {
                                                                                    img { src: "{av}" }
                                                                                } else {
                                                                                    span { "{init_c}" }
                                                                                }
                                                                                span { class: if *is_on { "spyjam-status-dot online" } else { "spyjam-status-dot" } }
                                                                            }
                                                                            div {
                                                                                style: "min-width:0;",
                                                                                div { style: "font-size:13px;font-weight:600;", "{disp}" }
                                                                                div { style: "font-size:11px;color:var(--text-muted);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "{sub_lbl}" }
                                                                            }
                                                                        }
                                                                        div {
                                                                            style: "display:flex;align-items:center;gap:8px;flex-shrink:0;",
                                                                            if let Some(ref tr_q) = listening_opt {
                                                                                {
                                                                                    let qs = tr_q.clone();
                                                                                    let ps = peer_snap.clone();
                                                                                    let pid_a = prof.id.clone();
                                                                                    rsx! {
                                                                                        button {
                                                                                            class: "spyjam-listen-btn",
                                                                                            onclick: move |_| {
                                                                                                listening_along_peer_id.set(Some(pid_a.clone()));
                                                                                                if let Some(ref po) = ps {
                                                                                                    if let Some(ref lt) = po.listening_track {
                                                                                                        if let Some(tr) = parse_track_from_peer_value(lt) {
                                                                                                            let seek_s = compute_live_seek_secs(po.listening_progress_secs, po.listening_updated_ms);
                                                                                                            play_f_along(tr);
                                                                                                            if seek_s > 2.0 {
                                                                                                                spawn(async move {
                                                                                                                    tokio::time::sleep(Duration::from_millis(900)).await;
                                                                                                                    let _ = document::eval(&format!("window.__spytifyPlayer && window.__spytifyPlayer.seek({seek_s});"));
                                                                                                                });
                                                                                                            }
                                                                                                            return;
                                                                                                        }
                                                                                                    }
                                                                                                }
                                                                                                let q = qs.clone();
                                                                                                let mut pl = play_f_along.clone();
                                                                                                spawn(async move {
                                                                                                    if let Ok(resolved) = ferrum::bot_engine::resolve_play_query(&q).await {
                                                                                                        pl(Track {
                                                                                                            id: format!("yt_{}", resolved.video_id),
                                                                                                            title: resolved.title,
                                                                                                            artist: resolved.artist,
                                                                                                            album: "Nghe cùng".to_string(),
                                                                                                            duration_secs: resolved.duration_secs.unwrap_or(0),
                                                                                                            path_or_url: resolved.video_id,
                                                                                                            cover_art: resolved.thumbnail,
                                                                                                            source: TrackSource::YouTube,
                                                                                                            file_size_bytes: None,
                                                                                                        });
                                                                                                    }
                                                                                                });
                                                                                            },
                                                                                            {if vi { "Nghe cùng" } else { "Listen" }}
                                                                                        }
                                                                                    }
                                                                                }
                                                                            }
                                                                            button {
                                                                                class: "settings-btn-sec",
                                                                                onclick: move |_| {
                                                                                    let now_fol;
                                                                                    {
                                                                                        let mut set = following_ids.write();
                                                                                        if set.contains(&fid) {
                                                                                            set.remove(&fid);
                                                                                            now_fol = false;
                                                                                        } else {
                                                                                            set.insert(fid.clone());
                                                                                            now_fol = true;
                                                                                        }
                                                                                    }
                                                                                    let c = cfg_fol.clone();
                                                                                    let m = my_id_fol.clone();
                                                                                    let f_c = fid.clone();
                                                                                    let u_c = my_u_fol.clone();
                                                                                    let d_c = my_d_fol.clone();
                                                                                    spawn(async move {
                                                                                        if now_fol {
                                                                                            let _ = push_cloud_follow(c, m, u_c, d_c, f_c).await;
                                                                                        } else {
                                                                                            let _ = remove_cloud_follow(c, m, f_c).await;
                                                                                        }
                                                                                    });
                                                                                },
                                                                                {if is_fol { if vi { "Đang theo dõi" } else { "Following" } } else { if vi { "Theo dõi" } else { "Follow" } }}
                                                                            }
                                                                            button {
                                                                                class: "spyjam-call-btn",
                                                                                onclick: move |_| {
                                                                                    let room = dm_room_id(&my_id, &p_msg.id);
                                                                                    unread_dm_senders.write().remove(&p_msg.id);
                                                                                    active_dm_user.set(Some(p_msg.clone()));
                                                                                    dm_messages.set(load_dm_local(&db_card, &room));
                                                                                    let c = cfg.clone();
                                                                                    spawn(async move {
                                                                                        if let Ok(rows) = fetch_dm_messages(c, room, 60).await {
                                                                                            if !rows.is_empty() {
                                                                                                dm_messages.set(rows);
                                                                                            }
                                                                                        }
                                                                                    });
                                                                                },
                                                                                SvgIcon { path_html: ICON_MESSAGE_SQUARE, size: 13 }
                                                                                span { {if vi { "Nhắn tin" } else { "Message" }} }
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        } else {
                                            {
                                                let cur_yt_srv = current_track().filter(|t| t.source == TrackSource::YouTube);
                                                let srv_id_wp = active_srv.as_ref().map(|s| s.id.clone()).unwrap_or_default();
                                                let ch_id_v = active_ch.as_ref().map(|c| c.id.clone()).unwrap_or_default();
                                                let is_voice_ch = active_ch.as_ref().map(|c| c.kind == "voice").unwrap_or(false);
                                                let is_connected_this_room = is_voice_ch && active_voice().as_ref().map(|v| v.0 == srv_id_wp && v.1 == ch_id_v).unwrap_or(false);
                                                let swp_rt = svc.rt_handle.clone();
                                                let dn_srv_wp = profile_name();
                                                let hdr_toggle_cls = if show_spyjam_members() { "voice-hdr-btn active" } else { "voice-hdr-btn" };
                                                let profiles_now = spyjam_profiles();

                                                if is_voice_ch {
                                                    let room_vpeers: Vec<&VoicePeer> = vpeers_now.values().filter(|vp| vp.channel_id == ch_id_v).collect();
                                                    let self_speaking = speakers_now.contains(&svc.user_id);
                                                    let self_tile_cls = if self_speaking { "voice-tile speaking" } else { "voice-tile" };
                                                    let my_disp = profile_name();
                                                    let my_av_ref = effective_avatar_src.as_deref();
                                                    let active_bot_opt = active_dj_bot().and_then(|bid| DJ_RADIO_BOTS.iter().find(|b| b.id == bid));

                                                    let mic_dock_cls = if voice_muted() { "voice-ctrl-btn danger" } else { "voice-ctrl-btn" };
                                                    let deaf_dock_cls = if voice_deafened() { "voice-ctrl-btn danger" } else { "voice-ctrl-btn" };
                                                    let scr_dock_cls = if voice_screen_sharing() { "voice-ctrl-btn active-white" } else { "voice-ctrl-btn" };
                                                    let wp_dock_cls = if active_watch_party().is_some() { "voice-ctrl-btn active-white" } else { "voice-ctrl-btn" };

                                                    let sid_join = srv_id_wp.clone();
                                                    let cid_join = ch_id_v.clone();
                                                    let cname_join = ch_header_name.clone();
                                                    let svc_join = svc_voice_btn.clone();
                                                    let dname_join = profile_name();

                                                    let rt_dock_mic = svc_voice_btn.rt_handle.clone();
                                                    let rt_dock_deaf = svc_voice_btn.rt_handle.clone();
                                                    let rt_dock_wp = svc_voice_btn.rt_handle.clone();
                                                    let rt_dock_leave = svc_voice_btn.rt_handle.clone();
                                                    let sid_dock_leave = srv_id_wp.clone();
                                                    let sid_dock_wp = srv_id_wp.clone();
                                                    let dn_dock_wp = profile_name();
                                                    let cur_yt_dock = cur_yt_srv.clone();
                                                    let voice_vol_ico_cls = if is_connected_this_room { "color:var(--emerald);display:flex;" } else { "color:#a1a1aa;display:flex;" };

                                                    rsx! {
                                                        div {
                                                            class: "spyjam-chat-header",
                                                            div {
                                                                style: "display:flex;align-items:center;gap:8px;font-weight:700;min-width:0;",
                                                                span { style: "{voice_vol_ico_cls}", SvgIcon { path_html: ICON_VOLUME, size: 16 } }
                                                                span { style: "white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "{ch_header_name}" }
                                                                span { style: "color:var(--border-bright);font-weight:400;", "|" }
                                                                span { style: "font-size:12px;font-weight:400;color:var(--text-muted);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;",
                                                                    {if vi { "Phòng đàm thoại thời gian thực" } else { "Real-time voice room" }}
                                                                }
                                                            }
                                                            button {
                                                                class: "{hdr_toggle_cls}",
                                                                title: if vi { "Hiện/ẩn danh sách thành viên" } else { "Toggle member list" },
                                                                onclick: move |_| show_spyjam_members.set(!show_spyjam_members()),
                                                                SvgIcon { path_html: ICON_USERS, size: 15 }
                                                            }
                                                        }
                                                        if !spyjam_notice().is_empty() {
                                                            div {
                                                                class: "spyjam-notice-bar",
                                                                span { style: "flex:1;min-width:0;", "{spyjam_notice()}" }
                                                                button {
                                                                    class: "ghost-icon-btn",
                                                                    style: "width:22px;height:22px;flex-shrink:0;",
                                                                    onclick: move |_| spyjam_notice.set(String::new()),
                                                                    SvgIcon { path_html: ICON_CLOSE, size: 12 }
                                                                }
                                                            }
                                                        }
                                                        div {
                                                            class: "voice-room-stage",
                                                            if is_connected_this_room && active_watch_party().is_some() && wp_expanded() {
                                                                {
                                                                    let wp_cur = active_watch_party().unwrap();
                                                                    let has_vid = !wp_cur.video_id.trim().is_empty();
                                                                    let embed_url = format!(
                                                                        "https://www.youtube.com/embed/{}?autoplay=1&rel=0&modestbranding=1",
                                                                        wp_cur.video_id.trim()
                                                                    );
                                                                    let rt_wp_search = svc_voice_btn.rt_handle.clone();
                                                                    let sid_wp_s = srv_id_wp.clone();
                                                                    let dn_wp_s = profile_name();
                                                                    let rt_wp_btn = svc_voice_btn.rt_handle.clone();
                                                                    let sid_wp_b = srv_id_wp.clone();
                                                                    let dn_wp_b = profile_name();
                                                                    let rt_wp_play = svc_voice_btn.rt_handle.clone();
                                                                    let sid_wp_p = srv_id_wp.clone();
                                                                    let dn_wp_p = profile_name();
                                                                    let rt_wp_q = svc_voice_btn.rt_handle.clone();
                                                                    let sid_wp_q = srv_id_wp.clone();
                                                                    let dn_wp_q = profile_name();
                                                                    let wp_header_title = if has_vid { wp_cur.title.clone() } else if vi { "Chọn video YouTube để xem chung".to_string() } else { "Pick a YouTube video to watch".to_string() };
                                                                    let panel_btn_cls = if wp_panel_open() { "voice-hdr-btn active" } else { "voice-hdr-btn" };
                                                                    let self_chip_cls = if self_speaking { "voice-compact-chip speaking" } else { "voice-compact-chip" };
                                                                    rsx! {
                                                                        div {
                                                                            class: "wp-stage-shell",
                                                                            div {
                                                                                class: "wp-stage-top",
                                                                                div {
                                                                                    style: "display:flex;align-items:center;gap:8px;min-width:0;flex:1;",
                                                                                    span { style: "color:var(--accent);display:flex;flex-shrink:0;", SvgIcon { path_html: ICON_TV, size: 15 } }
                                                                                    span { style: "font-size:12.5px;font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "{wp_header_title}" }
                                                                                    span { class: "badge-pill badge-crimson", style: "font-size:9px;", "WATCH PARTY" }
                                                                                }
                                                                                div {
                                                                                    style: "display:flex;align-items:center;gap:6px;flex-shrink:0;",
                                                                                    button {
                                                                                        class: "{panel_btn_cls}",
                                                                                        style: "width:28px;height:28px;",
                                                                                        title: if vi { "Ẩn/hiện tìm kiếm & hàng đợi" } else { "Toggle search & queue" },
                                                                                        onclick: move |_| wp_panel_open.set(!wp_panel_open()),
                                                                                        SvgIcon { path_html: ICON_QUEUE, size: 13 }
                                                                                    }
                                                                                    button {
                                                                                        class: "voice-hdr-btn",
                                                                                        style: "width:28px;height:28px;",
                                                                                        title: if vi { "Thu gọn về lưới phòng thoại" } else { "Minimize stage" },
                                                                                        onclick: move |_| wp_expanded.set(false),
                                                                                        SvgIcon { path_html: ICON_CHEVRON_DOWN, size: 13 }
                                                                                    }
                                                                                    button {
                                                                                        class: "voice-hdr-btn",
                                                                                        style: "width:28px;height:28px;color:#f87171;",
                                                                                        title: if vi { "Đóng Watch Party" } else { "Close Watch Party" },
                                                                                        onclick: move |_| active_watch_party.set(None),
                                                                                        SvgIcon { path_html: ICON_CLOSE, size: 13 }
                                                                                    }
                                                                                }
                                                                            }
                                                                            div {
                                                                                class: "wp-stage-body",
                                                                                div {
                                                                                    class: "wp-video-pane",
                                                                                    if has_vid {
                                                                                        iframe {
                                                                                            key: "wp_if_{wp_cur.video_id}",
                                                                                            src: "{embed_url}",
                                                                                            allow: "autoplay; encrypted-media; picture-in-picture",
                                                                                            allowfullscreen: "true",
                                                                                        }
                                                                                    } else {
                                                                                        div {
                                                                                            style: "text-align:center;padding:24px;color:var(--text-muted);max-width:340px;",
                                                                                            SvgIcon { path_html: ICON_TV, size: 32 }
                                                                                            p { style: "font-size:12.5px;margin-top:8px;",
                                                                                                {if vi { "Dán link YouTube hoặc gõ tên video ở bảng bên phải để phát cùng mọi người." } else { "Paste a YouTube link or search in the panel on the right to watch together." }}
                                                                                            }
                                                                                        }
                                                                                    }
                                                                                }
                                                                                if wp_panel_open() {
                                                                                    div {
                                                                                        class: "wp-side-panel",
                                                                                        div {
                                                                                            style: "display:flex;gap:6px;",
                                                                                            input {
                                                                                                class: "plain-input",
                                                                                                style: "flex:1;min-width:0;padding:6px 9px;font-size:11.5px;",
                                                                                                placeholder: if vi { "Dán link YouTube hoặc tìm..." } else { "YouTube URL or search..." },
                                                                                                value: "{wp_search_input()}",
                                                                                                oninput: move |e| wp_search_input.set(e.value()),
                                                                                                onkeydown: {
                                                                                                    let rt_k = rt_wp_search.clone();
                                                                                                    let sid_k = sid_wp_s.clone();
                                                                                                    let dn_k = dn_wp_s.clone();
                                                                                                    move |e: KeyboardEvent| {
                                                                                                        if e.key() == Key::Enter {
                                                                                                            let q = wp_search_input().trim().to_string();
                                                                                                            if q.is_empty() { return; }
                                                                                                            if let Some(vid) = extract_watch_party_video_id(&q) {
                                                                                                                let wp_new = WatchPartyState {
                                                                                                                    room_id: sid_k.clone(),
                                                                                                                    video_id: vid.clone(),
                                                                                                                    title: format!("YouTube ({vid})"),
                                                                                                                    host_name: dn_k.clone(),
                                                                                                                    is_playing: true,
                                                                                                                    position_secs: 0.0,
                                                                                                                    updated_ms: now_millis(),
                                                                                                                };
                                                                                                                active_watch_party.set(Some(wp_new.clone()));
                                                                                                                if let Some(ref rt) = rt_k {
                                                                                                                    rt.send_watch_party_sync(sid_k.clone(), wp_new);
                                                                                                                }
                                                                                                                wp_search_input.set(String::new());
                                                                                                            } else {
                                                                                                                wp_searching.set(true);
                                                                                                                spawn(async move {
                                                                                                                    if let Ok(items) = sources::youtube::search_youtube(&q).await {
                                                                                                                        wp_search_results.set(items.into_iter().take(8).map(search_result_to_track).collect());
                                                                                                                    }
                                                                                                                    wp_searching.set(false);
                                                                                                                });
                                                                                                            }
                                                                                                        }
                                                                                                    }
                                                                                                }
                                                                                            }
                                                                                            button {
                                                                                                class: "btn-primary-cta",
                                                                                                style: "padding:6px 10px;font-size:11px;flex-shrink:0;",
                                                                                                onclick: {
                                                                                                    let rt_b = rt_wp_btn.clone();
                                                                                                    let sid_b = sid_wp_b.clone();
                                                                                                    let dn_b = dn_wp_b.clone();
                                                                                                    move |_| {
                                                                                                        let q = wp_search_input().trim().to_string();
                                                                                                        if q.is_empty() { return; }
                                                                                                        if let Some(vid) = extract_watch_party_video_id(&q) {
                                                                                                            let wp_new = WatchPartyState {
                                                                                                                room_id: sid_b.clone(),
                                                                                                                video_id: vid.clone(),
                                                                                                                title: format!("YouTube ({vid})"),
                                                                                                                host_name: dn_b.clone(),
                                                                                                                is_playing: true,
                                                                                                                position_secs: 0.0,
                                                                                                                updated_ms: now_millis(),
                                                                                                            };
                                                                                                            active_watch_party.set(Some(wp_new.clone()));
                                                                                                            if let Some(ref rt) = rt_b {
                                                                                                                rt.send_watch_party_sync(sid_b.clone(), wp_new);
                                                                                                            }
                                                                                                            wp_search_input.set(String::new());
                                                                                                        } else {
                                                                                                            wp_searching.set(true);
                                                                                                            spawn(async move {
                                                                                                                if let Ok(items) = sources::youtube::search_youtube(&q).await {
                                                                                                                    wp_search_results.set(items.into_iter().take(8).map(search_result_to_track).collect());
                                                                                                                }
                                                                                                                wp_searching.set(false);
                                                                                                            });
                                                                                                        }
                                                                                                    }
                                                                                                },
                                                                                                SvgIcon { path_html: ICON_SEARCH, size: 13 }
                                                                                            }
                                                                                        }
                                                                                        if wp_searching() {
                                                                                            div { style: "font-size:11px;color:var(--text-muted);", {if vi { "Đang tìm video YouTube..." } else { "Searching YouTube..." }} }
                                                                                        }
                                                                                        if !wp_search_results().is_empty() {
                                                                                            div { style: "font-size:10px;font-weight:700;color:var(--text-muted);letter-spacing:0.05em;", {if vi { "KẾT QUẢ TÌM KIẾM" } else { "SEARCH RESULTS" }} }
                                                                                            for sr in wp_search_results().iter() {
                                                                                                {
                                                                                                    let vid_p = sr.path_or_url.clone();
                                                                                                    let tit_p = sr.title.clone();
                                                                                                    let art_p = sr.artist.clone();
                                                                                                    let rt_p = rt_wp_play.clone();
                                                                                                    let sid_p = sid_wp_p.clone();
                                                                                                    let dn_p = dn_wp_p.clone();
                                                                                                    let vid_q = sr.path_or_url.clone();
                                                                                                    let tit_q = sr.title.clone();
                                                                                                    let art_q = sr.artist.clone();
                                                                                                    rsx! {
                                                                                                        div {
                                                                                                            key: "wpsr_{sr.id}",
                                                                                                            class: "wp-q-row",
                                                                                                            div {
                                                                                                                style: "min-width:0;flex:1;",
                                                                                                                div { style: "font-size:11px;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "{sr.title}" }
                                                                                                                div { style: "font-size:10px;color:var(--text-muted);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "{sr.artist}" }
                                                                                                            }
                                                                                                            button {
                                                                                                                class: "ghost-icon-btn",
                                                                                                                style: "width:24px;height:24px;",
                                                                                                                title: if vi { "Phát ngay" } else { "Play now" },
                                                                                                                onclick: move |_| {
                                                                                                                    let wp_new = WatchPartyState {
                                                                                                                        room_id: sid_p.clone(),
                                                                                                                        video_id: vid_p.clone(),
                                                                                                                        title: format!("{tit_p} — {art_p}"),
                                                                                                                        host_name: dn_p.clone(),
                                                                                                                        is_playing: true,
                                                                                                                        position_secs: 0.0,
                                                                                                                        updated_ms: now_millis(),
                                                                                                                    };
                                                                                                                    active_watch_party.set(Some(wp_new.clone()));
                                                                                                                    if let Some(ref rt) = rt_p {
                                                                                                                        rt.send_watch_party_sync(sid_p.clone(), wp_new);
                                                                                                                    }
                                                                                                                },
                                                                                                                SvgIcon { path_html: ICON_PLAY, size: 12 }
                                                                                                            }
                                                                                                            button {
                                                                                                                class: "ghost-icon-btn",
                                                                                                                style: "width:24px;height:24px;",
                                                                                                                title: if vi { "Thêm vào hàng đợi Watch Party" } else { "Add to queue" },
                                                                                                                onclick: move |_| {
                                                                                                                    wp_queue.write().push((vid_q.clone(), tit_q.clone(), art_q.clone()));
                                                                                                                },
                                                                                                                SvgIcon { path_html: ICON_PLUS, size: 12 }
                                                                                                            }
                                                                                                        }
                                                                                                    }
                                                                                                }
                                                                                            }
                                                                                        }
                                                                                        div { style: "font-size:10px;font-weight:700;color:var(--text-muted);letter-spacing:0.05em;margin-top:4px;",
                                                                                            {if vi { format!("HÀNG ĐỢI CHUNG ({})", wp_queue().len()) } else { format!("SHARED QUEUE ({})", wp_queue().len()) }}
                                                                                        }
                                                                                        if wp_queue().is_empty() {
                                                                                            div { style: "font-size:11px;color:var(--text-muted);",
                                                                                                {if vi { "Chưa có video nào trong hàng đợi." } else { "Queue is empty." }}
                                                                                            }
                                                                                        } else {
                                                                                            for (qi, (q_vid, q_tit, q_art)) in wp_queue().iter().enumerate() {
                                                                                                {
                                                                                                    let qv = q_vid.clone();
                                                                                                    let qt = q_tit.clone();
                                                                                                    let qa = q_art.clone();
                                                                                                    let rt_q1 = rt_wp_q.clone();
                                                                                                    let sid_q1 = sid_wp_q.clone();
                                                                                                    let dn_q1 = dn_wp_q.clone();
                                                                                                    rsx! {
                                                                                                        div {
                                                                                                            key: "wpq_{qi}_{q_vid}",
                                                                                                            class: "wp-q-row",
                                                                                                            div {
                                                                                                                style: "min-width:0;flex:1;",
                                                                                                                div { style: "font-size:11px;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "{q_tit}" }
                                                                                                                div { style: "font-size:10px;color:var(--text-muted);", "{q_art}" }
                                                                                                            }
                                                                                                            button {
                                                                                                                class: "ghost-icon-btn",
                                                                                                                style: "width:22px;height:22px;",
                                                                                                                onclick: move |_| {
                                                                                                                    let wp_new = WatchPartyState {
                                                                                                                        room_id: sid_q1.clone(),
                                                                                                                        video_id: qv.clone(),
                                                                                                                        title: format!("{qt} — {qa}"),
                                                                                                                        host_name: dn_q1.clone(),
                                                                                                                        is_playing: true,
                                                                                                                        position_secs: 0.0,
                                                                                                                        updated_ms: now_millis(),
                                                                                                                    };
                                                                                                                    active_watch_party.set(Some(wp_new.clone()));
                                                                                                                    let mut wq = wp_queue.write();
                                                                                                                    if qi < wq.len() { wq.remove(qi); }
                                                                                                                    if let Some(ref rt) = rt_q1 {
                                                                                                                        rt.send_watch_party_sync(sid_q1.clone(), wp_new);
                                                                                                                    }
                                                                                                                },
                                                                                                                SvgIcon { path_html: ICON_PLAY, size: 11 }
                                                                                                            }
                                                                                                            button {
                                                                                                                class: "ghost-icon-btn",
                                                                                                                style: "width:22px;height:22px;color:#f87171;",
                                                                                                                onclick: move |_| {
                                                                                                                    let mut wq = wp_queue.write();
                                                                                                                    if qi < wq.len() { wq.remove(qi); }
                                                                                                                },
                                                                                                                SvgIcon { path_html: ICON_CLOSE, size: 11 }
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
                                                                        div {
                                                                            class: "voice-compact-strip",
                                                                            div {
                                                                                class: "{self_chip_cls}",
                                                                                if self_speaking { span { class: "voice-speaking-dot" } }
                                                                                span { {if vi { format!("{my_disp} (Bạn)") } else { format!("{my_disp} (You)") }} }
                                                                                if voice_muted() { SvgIcon { path_html: ICON_MIC_OFF, size: 11 } }
                                                                            }
                                                                            for vp in room_vpeers.iter() {
                                                                                {
                                                                                    let is_sp = speakers_now.contains(&vp.id);
                                                                                    let c_cls = if is_sp { "voice-compact-chip speaking" } else { "voice-compact-chip" };
                                                                                    rsx! {
                                                                                        div {
                                                                                            key: "vchip_{vp.id}",
                                                                                            class: "{c_cls}",
                                                                                            if is_sp { span { class: "voice-speaking-dot" } }
                                                                                            span { "{vp.display_name}" }
                                                                                            if vp.muted { SvgIcon { path_html: ICON_MIC_OFF, size: 11 } }
                                                                                        }
                                                                                    }
                                                                                }
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                            } else {
                                                                if is_connected_this_room {
                                                                    if let Some(ref wp_min) = active_watch_party() {
                                                                        button {
                                                                            class: "voice-collapsed-pill",
                                                                            style: "margin-bottom:8px;",
                                                                            onclick: move |_| wp_expanded.set(true),
                                                                            SvgIcon { path_html: ICON_TV, size: 14 }
                                                                            span { {format!("Watch Party • {}", wp_min.title)} }
                                                                        }
                                                                    }
                                                                }
                                                                div {
                                                                    class: "voice-stage-grid",
                                                                if !is_connected_this_room && room_vpeers.is_empty() {
                                                                    div {
                                                                        class: "voice-stage-empty",
                                                                        div {
                                                                            class: "voice-stage-empty-ico",
                                                                            SvgIcon { path_html: ICON_VOLUME, size: 28 }
                                                                        }
                                                                        h3 { style: "font-size:16px;font-weight:700;color:var(--text-primary);margin:2px 0 0;", "{ch_header_name}" }
                                                                        p { style: "font-size:12.5px;color:var(--text-muted);line-height:1.5;",
                                                                            {if vi {
                                                                                "Chưa có ai trong phòng thoại này. Bấm Tham gia phòng thoại ở bên dưới để bắt đầu trò chuyện."
                                                                            } else {
                                                                                "Nobody is in this voice room yet. Click Join Voice Room below to start talking."
                                                                            }}
                                                                        }
                                                                    }
                                                                }
                                                                if is_connected_this_room {
                                                                    div {
                                                                        key: "vtile_self",
                                                                        class: "{self_tile_cls}",
                                                                        {render_voice_tile_inner(&my_disp, my_av_ref, true, voice_muted(), self_speaking, voice_screen_sharing(), vi)}
                                                                    }
                                                                }
                                                                for vp in room_vpeers.iter() {
                                                                    {
                                                                        let is_sp = speakers_now.contains(&vp.id);
                                                                        let vp_cls = if is_sp { "voice-tile speaking" } else { "voice-tile" };
                                                                        let vp_av = profiles_now
                                                                            .iter()
                                                                            .find(|p| p.id == vp.id)
                                                                            .and_then(|p| p.avatar.as_deref());
                                                                        let vp_shr = !voice_remote_screen().is_empty() && voice_remote_screen() == vp.display_name;
                                                                        rsx! {
                                                                            div {
                                                                                key: "vtile_vp_{vp.id}",
                                                                                class: "{vp_cls}",
                                                                                {render_voice_tile_inner(&vp.display_name, vp_av, false, vp.muted, is_sp, vp_shr, vi)}
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                                if is_connected_this_room {
                                                                    for (lk_id, lk_name) in lk_parts_now.iter() {
                                                                        if !room_vpeers.iter().any(|vp| &vp.id == lk_id) {
                                                                            {
                                                                                let is_sp = speakers_now.contains(lk_id);
                                                                                let lk_cls = if is_sp { "voice-tile speaking" } else { "voice-tile" };
                                                                                let lk_av = profiles_now
                                                                                    .iter()
                                                                                    .find(|p| &p.id == lk_id)
                                                                                    .and_then(|p| p.avatar.as_deref());
                                                                                let lk_shr = !voice_remote_screen().is_empty() && &voice_remote_screen() == lk_name;
                                                                                rsx! {
                                                                                    div {
                                                                                        key: "vtile_lk_{lk_id}",
                                                                                        class: "{lk_cls}",
                                                                                        {render_voice_tile_inner(lk_name, lk_av, false, false, is_sp, lk_shr, vi)}
                                                                                    }
                                                                                }
                                                                            }
                                                                        }
                                                                    }
                                                                    if let Some(bot) = active_bot_opt {
                                                                        div {
                                                                            key: "vtile_dj_bot",
                                                                            class: "voice-tile dj-bot speaking",
                                                                            div {
                                                                                class: "voice-dj-top",
                                                                                div {
                                                                                    class: "voice-dj-live-pill",
                                                                                    span { style: "white-space:nowrap;overflow:hidden;text-overflow:ellipsis;color:#fff;", "{bot.stream_title}" }
                                                                                    span { class: "voice-dj-live-tag", "LIVE" }
                                                                                }
                                                                                button {
                                                                                    class: "ghost-icon-btn",
                                                                                    style: "width:24px;height:24px;background:rgba(0,0,0,0.8);border-radius:6px;color:#f87171;",
                                                                                    title: if vi { "Dừng Radio DJ" } else { "Stop Radio DJ" },
                                                                                    onclick: move |_| {
                                                                                        active_dj_bot.set(None);
                                                                                        let _ = document::eval("window.__spytifyPlayer && window.__spytifyPlayer.pause();");
                                                                                        is_playing.set(false);
                                                                                    },
                                                                                    SvgIcon { path_html: ICON_CLOSE, size: 12 }
                                                                                }
                                                                            }
                                                                            div {
                                                                                class: "voice-tile-avatar-wrap",
                                                                                div {
                                                                                    class: "voice-tile-avatar",
                                                                                    style: "background:rgba(16,185,129,0.16);color:#34d399;",
                                                                                    SvgIcon { path_html: ICON_RADIO, size: 34 }
                                                                                }
                                                                            }
                                                                            div {
                                                                                class: "voice-tile-tag",
                                                                                span { class: "voice-tile-name", "{bot.name}" }
                                                                                span {
                                                                                    class: "voice-badge-dj",
                                                                                    SvgIcon { path_html: ICON_RADIO, size: 10 }
                                                                                    span { "DJ" }
                                                                                }
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                                }
                                                            }
                                                            div {
                                                                class: "voice-controls-dock-wrap",
                                                                if !is_connected_this_room {
                                                                    div {
                                                                        class: "voice-reconnect-box",
                                                                        button {
                                                                            class: "voice-join-primary-btn",
                                                                            onclick: move |_| {
                                                                                let room = format!("spytify_{sid_join}_{cid_join}");
                                                                                active_voice.set(Some((sid_join.clone(), cid_join.clone(), cname_join.clone())));
                                                                                dm_call_connected.set(false);
                                                                                outgoing_call_target.set(None);
                                                                                let _ = document::eval("window.__spytifyVoice && window.__spytifyVoice.stopRingtone();");
                                                                                if let Some(ref rt) = svc_join.rt_handle {
                                                                                    rt.set_voice_state(sid_join.clone(), cid_join.clone(), voice_muted());
                                                                                }
                                                                                if svc_join.cloud_cfg.is_livekit_ready() {
                                                                                    if let Ok(tok) = create_livekit_token(
                                                                                        &svc_join.cloud_cfg.livekit_api_key,
                                                                                        &svc_join.cloud_cfg.livekit_api_secret,
                                                                                        &room,
                                                                                        &svc_join.user_id,
                                                                                        &dname_join,
                                                                                        3600,
                                                                                    ) {
                                                                                        join_livekit_voice_js(&svc_join.cloud_cfg.livekit_url, &tok, &room, !voice_muted() && !voice_deafened());
                                                                                    }
                                                                                }
                                                                            },
                                                                            SvgIcon { path_html: ICON_PHONE_CALL, size: 15 }
                                                                            span { {if vi { "Tham gia phòng thoại" } else { "Join Voice Room" }} }
                                                                        }
                                                                        button {
                                                                            class: "ghost-icon-btn",
                                                                            style: "width:auto;height:auto;padding:4px 8px;gap:6px;font-size:11.5px;color:var(--text-muted);",
                                                                            onclick: move |_| show_eq_modal.set(true),
                                                                            SvgIcon { path_html: ICON_SLIDERS, size: 13 }
                                                                            span { {if vi { "Cài đặt âm thanh" } else { "Audio Settings" }} }
                                                                        }
                                                                    }
                                                                } else if voice_controls_collapsed() {
                                                                    button {
                                                                        class: "voice-collapsed-pill",
                                                                        title: if vi { "Mở rộng bảng điều khiển cuộc gọi" } else { "Show voice controls" },
                                                                        onclick: move |_| voice_controls_collapsed.set(false),
                                                                        SvgIcon { path_html: ICON_CHEVRON_UP, size: 15 }
                                                                        span { {if vi { "Hiện điều khiển" } else { "Show controls" }} }
                                                                        if voice_screen_sharing() {
                                                                            span { style: "width:7px;height:7px;border-radius:50%;background:#ef4444;" }
                                                                        }
                                                                    }
                                                                } else {
                                                                    div {
                                                                        class: "voice-controls-dock",
                                                                        button {
                                                                            class: "{mic_dock_cls}",
                                                                            title: "{mic_btn_lbl}",
                                                                            onclick: move |_| {
                                                                                let next = !voice_muted();
                                                                                voice_muted.set(next);
                                                                                let _ = document::eval(&format!("window.__spytifyVoice && window.__spytifyVoice.setMuted({next});"));
                                                                                if let (Some((sid, cid, _)), Some(ref r)) = (active_voice(), &rt_dock_mic) {
                                                                                    r.set_voice_state(sid, cid, next);
                                                                                }
                                                                            },
                                                                            SvgIcon { path_html: if voice_muted() { ICON_MIC_OFF } else { ICON_MIC }, size: 18 }
                                                                        }
                                                                        button {
                                                                            class: "{deaf_dock_cls}",
                                                                            title: "{deaf_btn_lbl}",
                                                                            onclick: move |_| {
                                                                                let next = !voice_deafened();
                                                                                voice_deafened.set(next);
                                                                                if next { voice_muted.set(true); }
                                                                                let _ = document::eval(&format!("window.__spytifyVoice && window.__spytifyVoice.setDeafened({next});"));
                                                                                if let (Some((sid, cid, _)), Some(ref r)) = (active_voice(), &rt_dock_deaf) {
                                                                                    r.set_voice_state(sid, cid, voice_muted());
                                                                                }
                                                                            },
                                                                            SvgIcon { path_html: if voice_deafened() { ICON_HEADPHONES_OFF } else { ICON_HEADPHONES }, size: 18 }
                                                                        }
                                                                        button {
                                                                            class: "{scr_dock_cls}",
                                                                            title: if voice_screen_sharing() {
                                                                                if vi { "Dừng chia sẻ màn hình" } else { "Stop Screen Share" }
                                                                            } else {
                                                                                if vi { "Chia sẻ màn hình" } else { "Share Screen" }
                                                                            },
                                                                            onclick: move |_| {
                                                                                let want = !voice_screen_sharing();
                                                                                let fps = voice_screen_fps();
                                                                                let _ = document::eval(&format!("window.__spytifyVoice && window.__spytifyVoice.setScreenShare({want}, {fps});"));
                                                                            },
                                                                            SvgIcon { path_html: ICON_MONITOR, size: 18 }
                                                                        }
                                                                        if voice_screen_sharing() {
                                                                            {
                                                                                let fps_lbl = format!("{}fps", voice_screen_fps());
                                                                                rsx! {
                                                                                    button {
                                                                                        class: "voice-fps-pill",
                                                                                        title: if vi { "Đổi 30fps / 60fps" } else { "Toggle 30fps / 60fps" },
                                                                                        onclick: move |_| {
                                                                                            let next_fps = if voice_screen_fps() == 60 { 30 } else { 60 };
                                                                                            voice_screen_fps.set(next_fps);
                                                                                            let _ = document::eval(&format!("window.__spytifyVoice && window.__spytifyVoice.setScreenShare(true, {next_fps});"));
                                                                                        },
                                                                                        "{fps_lbl}"
                                                                                    }
                                                                                }
                                                                            }
                                                                        }
                                                                        button {
                                                                            class: "{wp_dock_cls}",
                                                                            title: if active_watch_party().is_some() {
                                                                                if vi { "Đóng Watch Party" } else { "Close Watch Party" }
                                                                            } else {
                                                                                if vi { "Xem YouTube chung (Watch Party)" } else { "Watch YouTube Together" }
                                                                            },
                                                                            onclick: move |_| {
                                                                                if active_watch_party().is_some() {
                                                                                    active_watch_party.set(None);
                                                                                } else if let Some(ref yt_tr) = cur_yt_dock {
                                                                                    let wp = WatchPartyState {
                                                                                        room_id: sid_dock_wp.clone(),
                                                                                        video_id: yt_tr.path_or_url.clone(),
                                                                                        title: yt_tr.title.clone(),
                                                                                        host_name: dn_dock_wp.clone(),
                                                                                        is_playing: is_playing(),
                                                                                        position_secs: current_time(),
                                                                                        updated_ms: now_millis(),
                                                                                    };
                                                                                    wp_expanded.set(true);
                                                                                    wp_panel_open.set(true);
                                                                                    active_watch_party.set(Some(wp.clone()));
                                                                                    if let Some(ref rt) = rt_dock_wp {
                                                                                        rt.send_watch_party_sync(sid_dock_wp.clone(), wp);
                                                                                    }
                                                                                } else {
                                                                                    let wp = WatchPartyState {
                                                                                        room_id: sid_dock_wp.clone(),
                                                                                        video_id: String::new(),
                                                                                        title: if vi { "Watch Party YouTube".to_string() } else { "YouTube Watch Party".to_string() },
                                                                                        host_name: dn_dock_wp.clone(),
                                                                                        is_playing: false,
                                                                                        position_secs: 0.0,
                                                                                        updated_ms: now_millis(),
                                                                                    };
                                                                                    wp_expanded.set(true);
                                                                                    wp_panel_open.set(true);
                                                                                    active_watch_party.set(Some(wp));
                                                                                }
                                                                            },
                                                                            SvgIcon { path_html: ICON_TV, size: 18 }
                                                                        }
                                                                        button {
                                                                            class: "voice-ctrl-btn",
                                                                            title: if vi { "Cài đặt âm thanh & EQ" } else { "Audio & EQ Settings" },
                                                                            onclick: move |_| show_eq_modal.set(true),
                                                                            SvgIcon { path_html: ICON_SLIDERS, size: 18 }
                                                                        }
                                                                        button {
                                                                            class: "voice-ctrl-btn",
                                                                            title: if vi { "Mời thành viên vào phòng thoại" } else { "Invite members" },
                                                                            onclick: move |_| show_invite_server_modal.set(true),
                                                                            SvgIcon { path_html: ICON_USER_PLUS, size: 18 }
                                                                        }
                                                                        button {
                                                                            class: "voice-leave-pill",
                                                                            title: if vi { "Rời phòng thoại" } else { "Leave Voice Room" },
                                                                            onclick: move |_| {
                                                                                let _ = document::eval("window.__spytifyVoice && (window.__spytifyVoice.stopRingtone(), window.__spytifyVoice.leave());");
                                                                                if let Some(ref r) = rt_dock_leave {
                                                                                    r.leave_voice(sid_dock_leave.clone());
                                                                                }
                                                                                active_voice.set(None);
                                                                                dm_call_connected.set(false);
                                                                                outgoing_call_target.set(None);
                                                                                voice_muted.set(false);
                                                                                voice_deafened.set(false);
                                                                                voice_screen_sharing.set(false);
                                                                                voice_remote_screen.set(String::new());
                                                                            },
                                                                            SvgIcon { path_html: ICON_PHONE_OFF, size: 16 }
                                                                            span { {if vi { "Rời phòng" } else { "Leave" }} }
                                                                        }
                                                                        button {
                                                                            class: "voice-collapse-btn",
                                                                            title: if vi { "Ẩn thanh điều khiển" } else { "Collapse controls" },
                                                                            onclick: move |_| voice_controls_collapsed.set(true),
                                                                            SvgIcon { path_html: ICON_CHEVRON_DOWN, size: 16 }
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                } else {
                                                    rsx! {
                                                        div {
                                                            class: "spyjam-chat-header",
                                                            div {
                                                                style: "display:flex;align-items:center;gap:8px;font-weight:700;",
                                                                span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_HASH, size: 16 } }
                                                                span { "{ch_header_name}" }
                                                            }
                                                            div {
                                                                style: "display:flex;align-items:center;gap:8px;",
                                                                if let Some(ref yt_tr) = cur_yt_srv {
                                                                    {
                                                                        let ytr = yt_tr.clone();
                                                                        let sid_w = srv_id_wp.clone();
                                                                        let rt_w = swp_rt.clone();
                                                                        let dn_w = dn_srv_wp.clone();
                                                                        rsx! {
                                                                            button {
                                                                                class: "spyjam-listen-btn",
                                                                                onclick: move |_| {
                                                                                    let wp = WatchPartyState {
                                                                                        room_id: sid_w.clone(),
                                                                                        video_id: ytr.path_or_url.clone(),
                                                                                        title: ytr.title.clone(),
                                                                                        host_name: dn_w.clone(),
                                                                                        is_playing: is_playing(),
                                                                                        position_secs: current_time(),
                                                                                        updated_ms: now_millis(),
                                                                                    };
                                                                                    active_watch_party.set(Some(wp.clone()));
                                                                                    show_mv_pip.set(true);
                                                                                    let _ = document::eval("window.__spytifyPlayer && window.__spytifyPlayer.setMvVisible(true);");
                                                                                    if let Some(ref rt) = rt_w {
                                                                                        rt.send_watch_party_sync(sid_w.clone(), wp);
                                                                                    }
                                                                                },
                                                                                SvgIcon { path_html: ICON_TV, size: 13 }
                                                                                span { style: "margin-left:5px;", {if vi { "Xem MV cùng" } else { "Watch Party" }} }
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                                button {
                                                                    class: "{hdr_toggle_cls}",
                                                                    title: if vi { "Hiện/ẩn bảng bên phải" } else { "Toggle right panel" },
                                                                    onclick: move |_| show_spyjam_members.set(!show_spyjam_members()),
                                                                    SvgIcon { path_html: ICON_USERS, size: 15 }
                                                                }
                                                            }
                                                        }
                                                        if !spyjam_notice().is_empty() {
                                                            div {
                                                                class: "spyjam-notice-bar",
                                                                span { style: "flex:1;min-width:0;", "{spyjam_notice()}" }
                                                                button {
                                                                    class: "ghost-icon-btn",
                                                                    style: "width:22px;height:22px;flex-shrink:0;",
                                                                    onclick: move |_| spyjam_notice.set(String::new()),
                                                                    SvgIcon { path_html: ICON_CLOSE, size: 12 }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                            if !active_ch.as_ref().map(|c| c.kind == "voice").unwrap_or(false) {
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
                                                        let init_c = sender_name.chars().next().unwrap_or('S').to_uppercase().to_string();
                                                        rsx! {
                                                            div {
                                                                key: "{m.id}",
                                                                class: "spyjam-msg-row",
                                                                div {
                                                                    class: "spyjam-avatar-wrap",
                                                                    style: "width:30px;height:30px;font-size:10px;",
                                                                    span { "{init_c}" }
                                                                }
                                                                div {
                                                                    style: "min-width:0;flex:1;",
                                                                    div {
                                                                        class: "spyjam-msg-head",
                                                                        span { style: "{sender_style}", "{sender_name}" }
                                                                        span { style: "font-size:10px;color:var(--text-muted);", "@{m.sender_username}" }
                                                                    }
                                                                    if !m.content.is_empty() {
                                                                        p { style: "color:#d4d4d8;font-size:12.5px;margin-top:2px;", "{m.content}" }
                                                                    }
                                                                    if let Some(ref img_u) = m.image_url.as_ref().filter(|s| !s.is_empty()) {
                                                                        {
                                                                            let lb_u = (*img_u).clone();
                                                                            rsx! {
                                                                                img {
                                                                                    class: "chat-msg-img",
                                                                                    src: "{lb_u}",
                                                                                    onclick: move |_| lightbox_image_url.set(Some(lb_u.clone())),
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
                                            div {
                                                class: "spyjam-chat-input-bar",
                                                if let Some(ref ch_img_prev) = pending_chat_image() {
                                                    div {
                                                        class: "chat-pending-img-bar",
                                                        img { src: "{ch_img_prev}" }
                                                        div {
                                                            style: "min-width:0;flex:1;font-size:12px;color:var(--text-secondary);",
                                                            {if vi { "Ảnh đính kèm sẵn sàng gửi (Ctrl+V)" } else { "Image ready to send" }}
                                                        }
                                                        button {
                                                            class: "ghost-icon-btn",
                                                            onclick: move |_| pending_chat_image.set(None),
                                                            SvgIcon { path_html: ICON_CLOSE, size: 14 }
                                                        }
                                                    }
                                                }
                                                {
                                                    let slash_matches = filter_slash_commands(&spyjam_draft());
                                                    if !slash_matches.is_empty() {
                                                        rsx! {
                                                            div {
                                                                class: "slash-cmd-popover",
                                                                div {
                                                                    class: "slash-cmd-head",
                                                                    {if vi { "LỆNH BOT NHẠC" } else { "MUSIC BOT COMMANDS" }}
                                                                }
                                                                for cmd in slash_matches {
                                                                    {
                                                                        let ins = cmd.insert_text.to_string();
                                                                        rsx! {
                                                                            button {
                                                                                key: "scmd_{cmd.name}",
                                                                                class: "slash-cmd-item",
                                                                                onclick: move |_| spyjam_draft.set(ins.clone()),
                                                                                div {
                                                                                    style: "min-width:0;flex:1;",
                                                                                    div {
                                                                                        style: "display:flex;align-items:baseline;flex-wrap:wrap;",
                                                                                        span { class: "slash-cmd-name", "{cmd.name}" }
                                                                                        span { class: "slash-cmd-syntax", "{cmd.syntax}" }
                                                                                    }
                                                                                    div { class: "slash-cmd-desc", "{cmd.description}" }
                                                                                }
                                                                                span { class: "slash-cmd-cat", "{cmd.category}" }
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    } else {
                                                        rsx! {}
                                                    }
                                                }
                                                div {
                                                    class: "spyjam-input-pill",
                                                    button {
                                                        class: "ghost-icon-btn",
                                                        style: "width:28px;height:28px;flex-shrink:0;",
                                                        title: if vi { "Gửi ảnh (hoặc Ctrl+V để dán)" } else { "Attach image (or Ctrl+V)" },
                                                        onclick: move |_| {
                                                            let _ = document::eval("window.__spytifyPlayer && window.__spytifyPlayer.pickChatImage('server');");
                                                        },
                                                        SvgIcon { path_html: ICON_IMAGE, size: 15 }
                                                    }
                                                    input {
                                                        "data-chat-paste": "server",
                                                        placeholder: "Nhắn vào #{ch_header_name}, Ctrl+V dán ảnh hoặc gõ `/`...",
                                                        value: "{spyjam_draft()}",
                                                        oninput: move |e| spyjam_draft.set(e.value()),
                                                        onkeydown: {
                                                            let s = svc_chat.clone();
                                                            let mut pb = play_bot_cb.clone();
                                                            move |e: KeyboardEvent| {
                                                                if e.key() == Key::Enter {
                                                                    send_spyjam_msg(&s, selected_server_id(), selected_channel_id(), spyjam_draft, pending_chat_image, spyjam_messages, spyjam_notice, queue, is_playing, &mut pb);
                                                                }
                                                            }
                                                        }
                                                    }
                                                    button {
                                                        class: "spyjam-send-btn",
                                                        onclick: move |_| {
                                                            send_spyjam_msg(&svc_chat, selected_server_id(), selected_channel_id(), spyjam_draft, pending_chat_image, spyjam_messages, spyjam_notice, queue, is_playing, &mut play_bot_cb);
                                                        },
                                                        SvgIcon { path_html: ICON_SEND, size: 14 }
                                                    }
                                                }
                                            }
                                            }
                                        }
                                    }

                                    if spyjam_friends_mode() || show_spyjam_members() {
                                        div {
                                            class: "spyjam-rail-right",
                                            "data-tour": "spyjam-active",
                                            if !spyjam_friends_mode() {
                                                div {
                                                    style: "display:flex;align-items:center;gap:6px;margin-top:4px;font-size:10.5px;color:var(--text-muted);font-weight:700;letter-spacing:0.05em;",
                                                    SvgIcon { path_html: ICON_RADIO, size: 13 }
                                                    span { "RADIO DJ 24/7" }
                                                }
                                                div {
                                                    style: "display:flex;flex-direction:column;gap:6px;",
                                                    for bot in DJ_RADIO_BOTS {
                                                        {
                                                            let is_bot_on = active_dj_bot().as_deref() == Some(bot.id);
                                                            let bot_cls = if is_bot_on { "dj-bot-card active" } else { "dj-bot-card" };
                                                            let bid = bot.id.to_string();
                                                            let bname = bot.name.to_string();
                                                            let btitle = bot.stream_title.to_string();
                                                            let bstream = bot.stream_id.to_string();
                                                            let mut p_bot = play_listen_cb.clone();
                                                            rsx! {
                                                                button {
                                                                    key: "dj_{bot.id}",
                                                                    class: "{bot_cls}",
                                                                    onclick: move |_| {
                                                                        active_dj_bot.set(Some(bid.clone()));
                                                                        let tr = Track {
                                                                            id: format!("yt_{bstream}"),
                                                                            title: btitle.clone(),
                                                                            artist: bname.clone(),
                                                                            album: "Spy Jam Radio 24/7".to_string(),
                                                                            duration_secs: 0,
                                                                            path_or_url: bstream.clone(),
                                                                            cover_art: Some(format!("https://i.ytimg.com/vi/{bstream}/hqdefault.jpg")),
                                                                            source: TrackSource::YouTube,
                                                                            file_size_bytes: None,
                                                                        };
                                                                        p_bot(tr);
                                                                        spyjam_notice.set(format!("Đang phát kênh {bname}: {btitle}"));
                                                                    },
                                                                    div {
                                                                        style: "min-width:0;flex:1;",
                                                                        div { style: "font-size:11.5px;font-weight:700;color:var(--text-primary);display:flex;align-items:center;gap:6px;",
                                                                            span { class: "emerald-dot" }
                                                                            span { "{bot.name}" }
                                                                        }
                                                                        div { style: "font-size:10px;color:var(--text-muted);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;margin-top:2px;", "{bot.genre}" }
                                                                    }
                                                                    span { style: "color:var(--accent);display:flex;flex-shrink:0;", SvgIcon { path_html: ICON_PLAY, size: 12 } }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            div {
                                                style: "display:flex;align-items:center;gap:6px;margin-top:6px;font-size:10.5px;color:var(--text-muted);font-weight:700;letter-spacing:0.05em;",
                                                SvgIcon { path_html: if spyjam_friends_mode() { ICON_AUDIO_LINES } else { ICON_USERS }, size: 13 }
                                                span {
                                                    {if spyjam_friends_mode() {
                                                        if vi { "ĐANG HOẠT ĐỘNG".to_string() } else { "ACTIVE NOW".to_string() }
                                                    } else {
                                                        format!("TRỰC TUYẾN ({})", online_peers().len())
                                                    }}
                                                }
                                            }
                                            div {
                                                style: "flex:1;overflow-y:auto;display:flex;flex-direction:column;gap:8px;",
                                                if spyjam_friends_mode() && online_peers().is_empty() {
                                                    div {
                                                        class: "active-now-empty",
                                                        div { style: "font-size:12px;font-weight:700;color:var(--text-primary);",
                                                            {if vi { "Chưa có ai đang hoạt động" } else { "Quiet for now" }}
                                                        }
                                                        div { style: "font-size:11px;line-height:1.5;color:var(--text-muted);",
                                                            {if vi {
                                                                "Khi bạn bè nghe nhạc hoặc vào phòng thoại, hoạt động của họ sẽ hiển thị tại đây."
                                                            } else {
                                                                "When friends listen to music or join voice rooms, their activity will show up here."
                                                            }}
                                                        }
                                                    }
                                                } else if online_peers().is_empty() {
                                                    p { style: "font-size:11px;color:var(--text-muted);", "Chưa có thành viên khác online." }
                                                }
                                                for p in online_peers().values() {
                                                    {
                                                        let pid_r = p.id.clone();
                                                        let p_lt = p.listening_track.clone();
                                                        let p_prog = p.listening_progress_secs;
                                                        let p_upd = p.listening_updated_ms;
                                                        let mut play_r = play_listen_cb.clone();
                                                        rsx! {
                                                            div {
                                                                key: "{p.id}",
                                                                class: "active-now-card",
                                                                div {
                                                                    style: "display:flex;align-items:center;gap:6px;font-size:12px;font-weight:600;",
                                                                    span { class: "emerald-dot" }
                                                                    span { "{p.display_name}" }
                                                                }
                                                                if let Some(ref tr_name) = p.listening {
                                                                    {
                                                                        let tr_q = tr_name.clone();
                                                                        rsx! {
                                                                            div {
                                                                                style: "display:flex;align-items:center;justify-content:space-between;gap:6px;",
                                                                                span { style: "font-size:10px;color:var(--accent);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "♪ {tr_name}" }
                                                                                button {
                                                                                    class: "settings-btn-sec",
                                                                                    style: "padding:2px 6px;font-size:10px;flex-shrink:0;",
                                                                                    onclick: move |_| {
                                                                                        listening_along_peer_id.set(Some(pid_r.clone()));
                                                                                        if let Some(ref lt) = p_lt {
                                                                                            if let Some(tr) = parse_track_from_peer_value(lt) {
                                                                                                let seek_s = compute_live_seek_secs(p_prog, p_upd);
                                                                                                play_r(tr);
                                                                                                if seek_s > 2.0 {
                                                                                                    spawn(async move {
                                                                                                        tokio::time::sleep(Duration::from_millis(900)).await;
                                                                                                        let _ = document::eval(&format!("window.__spytifyPlayer && window.__spytifyPlayer.seek({seek_s});"));
                                                                                                    });
                                                                                                }
                                                                                                return;
                                                                                            }
                                                                                        }
                                                                                        let q = tr_q.clone();
                                                                                        let mut pl = play_r.clone();
                                                                                        spawn(async move {
                                                                                            if let Ok(resolved) = ferrum::bot_engine::resolve_play_query(&q).await {
                                                                                                pl(Track {
                                                                                                    id: format!("yt_{}", resolved.video_id),
                                                                                                    title: resolved.title,
                                                                                                    artist: resolved.artist,
                                                                                                    album: "Nghe cùng".to_string(),
                                                                                                    duration_secs: resolved.duration_secs.unwrap_or(0),
                                                                                                    path_or_url: resolved.video_id,
                                                                                                    cover_art: resolved.thumbnail,
                                                                                                    source: TrackSource::YouTube,
                                                                                                    file_size_bytes: None,
                                                                                                });
                                                                                            }
                                                                                        });
                                                                                    },
                                                                                    {if vi { "Nghe cùng" } else { "Listen" }}
                                                                                }
                                                                            }
                                                                        }
                                                                    }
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
                        }
                    }
                }

                // Slide-in Queue Drawer (Hàng đợi & Smart DJ — QueueModal.tsx exact parity)
                if show_queue_drawer() {
                    {
                        let mode_now = smartdj_mode();
                        let mode_label = match mode_now.as_str() {
                            "fresh" => "FRESH",
                            "mix" => "MIX",
                            _ => if vi { "Tắt" } else { "Off" },
                        };
                        let mode_pill_cls = if mode_now != "off" {
                            "queue-mode-pill fresh"
                        } else {
                            "queue-mode-pill"
                        };
                        let sdj_picks_now = smartdj_picks();
                        let q_snap = queue();
                        let q_all = q_snap.tracks.clone();
                        let cur_pos_opt = cur_track.as_ref().and_then(|c| {
                            q_all.iter().position(|t| t.id == c.id)
                        });
                        let upcoming_entries: Vec<(usize, Track)> = if let Some(ci) = cur_pos_opt {
                            ((ci + 1)..q_all.len())
                                .chain(0..ci)
                                .map(|i| (i, q_all[i].clone()))
                                .collect()
                        } else {
                            q_all.iter().cloned().enumerate().collect()
                        };
                        let upcoming_len = upcoming_entries.len();
                        let (mut cnt_yt, mut cnt_sc, mut cnt_aud) = (0usize, 0usize, 0usize);
                        for (_, ut) in &upcoming_entries {
                            match ut.source {
                                TrackSource::YouTube => cnt_yt += 1,
                                TrackSource::SoundCloud => cnt_sc += 1,
                                TrackSource::Audius => cnt_aud += 1,
                                TrackSource::Local => {}
                            }
                        }
                        let has_online_q = cnt_yt > 0 || cnt_sc > 0 || cnt_aud > 0;
                        let (flt_yt, flt_sc, flt_aud) = queue_source_filter();
                        let filtered_upcoming: Vec<(usize, usize, Track)> = upcoming_entries
                            .iter()
                            .enumerate()
                            .filter(|(_, (_, ut))| match ut.source {
                                TrackSource::YouTube => flt_yt,
                                TrackSource::SoundCloud => flt_sc,
                                TrackSource::Audius => flt_aud,
                                TrackSource::Local => true,
                            })
                            .map(|(up_pos, (orig_idx, ut))| (up_pos, *orig_idx, ut.clone()))
                            .collect();
                        let q_sub = if upcoming_len > 0 {
                            if vi {
                                format!("{upcoming_len} bài hát trong danh sách")
                            } else {
                                format!("{upcoming_len} tracks in queue")
                            }
                        } else if vi {
                            "Smart DJ tự động nối tiếp".to_string()
                        } else {
                            "Smart DJ auto-advancing".to_string()
                        };
                        let refresh_title = if vi { "Làm mới gợi ý Smart DJ" } else { "Refresh Smart DJ picks" };
                        let mode_btn_title = if vi { "Bấm để đổi chế độ Smart DJ (Fresh / Mix / Tắt)" } else { "Cycle Smart DJ mode: FRESH / MIX / Off" };
                        rsx! {
                            div {
                                class: "queue-backdrop",
                                onclick: move |_| show_queue_drawer.set(false),
                            }
                            aside {
                                class: "side-drawer",
                                "data-tour": "queue-drawer",
                                div {
                                    class: "drawer-head",
                                    div {
                                        style: "display:flex;align-items:center;gap:10px;min-width:0;",
                                        span { class: "queue-icon-tile", SvgIcon { path_html: ICON_QUEUE, size: 15 } }
                                        div {
                                            style: "min-width:0;",
                                            div { style: "font-size:13.5px;font-weight:700;color:#fff;",
                                                {if vi { "Hàng đợi & Smart DJ" } else { "Queue & Smart DJ" }}
                                            }
                                            div { style: "font-size:11px;color:var(--text-muted);font-variant-numeric:tabular-nums;", "{q_sub}" }
                                        }
                                    }
                                    div {
                                        style: "display:flex;align-items:center;gap:6px;",
                                        "data-tour": "queue-smartdj-controls",
                                        button {
                                            class: "{mode_pill_cls}",
                                            title: "{mode_btn_title}",
                                            onclick: {
                                                let mut r_mode = ref_sdj_mode_btn.clone();
                                                move |_| {
                                                    let next_mode = match smartdj_mode().as_str() {
                                                        "fresh" => "mix",
                                                        "mix" => "off",
                                                        _ => "fresh",
                                                    };
                                                    smartdj_mode.set(next_mode.to_string());
                                                    r_mode(Some(next_mode), false);
                                                }
                                            },
                                            SvgIcon { path_html: ICON_AUDIO_LINES, size: 12 }
                                            span { "{mode_label}" }
                                        }
                                        button {
                                            class: "ghost-icon-btn",
                                            style: "width:26px;height:26px;",
                                            title: "{refresh_title}",
                                            onclick: {
                                                let mut r_ref = ref_sdj_refresh_btn.clone();
                                                move |_| {
                                                    if smartdj_mode() == "off" {
                                                        smartdj_mode.set("fresh".to_string());
                                                        r_ref(Some("fresh"), true);
                                                    } else {
                                                        r_ref(None, true);
                                                    }
                                                }
                                            },
                                            SvgIcon { path_html: ICON_REFRESH, size: 13 }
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
                                    onmouseup: move |_| {
                                        drag_queue_from.set(None);
                                        drag_queue_over.set(None);
                                    },
                                    onmouseleave: move |_| {
                                        drag_queue_from.set(None);
                                        drag_queue_over.set(None);
                                    },

                                    // 1. NOW PLAYING
                                    if let Some(ref cur_q) = cur_track {
                                        div {
                                            div {
                                                class: "queue-rec-heading",
                                                span { {if vi { "ĐANG PHÁT" } else { "NOW PLAYING" }} }
                                                if is_playing() {
                                                    span { style: "color:var(--emerald);display:flex;align-items:center;gap:5px;font-size:10px;text-transform:none;",
                                                        span { class: "emerald-dot" }
                                                        span { {if vi { "Đang phát" } else { "Playing" }} }
                                                    }
                                                }
                                            }
                                            div {
                                                class: "queue-now-card",
                                                div {
                                                    class: "queue-now-art",
                                                    if let Some(ref cov) = cur_q.cover_art {
                                                        img { src: "{cov}" }
                                                    } else {
                                                        SvgIcon { path_html: ICON_MUSIC, size: 16 }
                                                    }
                                                    if is_playing() {
                                                        div {
                                                            class: "queue-now-spin-overlay",
                                                            span { class: "disc-spin", style: "display:flex;", SvgIcon { path_html: ICON_DISC, size: 18 } }
                                                        }
                                                    }
                                                }
                                                div {
                                                    style: "flex:1;min-width:0;",
                                                    div { class: "track-title", style: "font-size:12.5px;", "{cur_q.title}" }
                                                    div { class: "track-artist", style: "font-size:11px;", "{cur_q.artist}" }
                                                }
                                                if cur_q.duration_secs > 0 {
                                                    span { class: "track-dur", "{format_duration(cur_q.duration_secs as f64)}" }
                                                }
                                            }
                                        }
                                    }

                                    // 2. UP NEXT QUEUE
                                    div {
                                        div {
                                            class: "queue-rec-heading",
                                            div {
                                                style: "display:flex;align-items:center;gap:6px;",
                                                SvgIcon { path_html: ICON_QUEUE, size: 13 }
                                                span { {if vi { "BÀI TIẾP THEO" } else { "UP NEXT" }} }
                                            }
                                            div {
                                                style: "display:flex;align-items:center;gap:4px;",
                                                button {
                                                    class: if q_snap.is_shuffle { "ghost-icon-btn active" } else { "ghost-icon-btn" },
                                                    style: "width:22px;height:22px;",
                                                    title: if vi { "Trộn bài" } else { "Shuffle" },
                                                    onclick: move |_| {
                                                        let mut q = queue.write();
                                                        q.is_shuffle = !q.is_shuffle;
                                                    },
                                                    SvgIcon { path_html: ICON_SHUFFLE, size: 12 }
                                                }
                                                button {
                                                    class: if q_snap.repeat_mode != RepeatMode::Off { "ghost-icon-btn active" } else { "ghost-icon-btn" },
                                                    style: "width:22px;height:22px;",
                                                    title: if vi { "Lặp lại" } else { "Repeat" },
                                                    onclick: move |_| {
                                                        let mut q = queue.write();
                                                        q.repeat_mode = q.repeat_mode.cycle();
                                                    },
                                                    SvgIcon { path_html: ICON_REPEAT, size: 12 }
                                                }
                                                if upcoming_len > 0 {
                                                    button {
                                                        class: "settings-btn-sec",
                                                        style: "padding:2px 7px;font-size:10px;",
                                                        onclick: move |_| queue.write().clear(),
                                                        {if vi { "Xoá hết" } else { "Clear" }}
                                                    }
                                                }
                                            }
                                        }
                                        if has_online_q {
                                            div {
                                                class: "queue-src-filters",
                                                if cnt_yt > 0 {
                                                    {
                                                        let c_cls = if flt_yt { "queue-src-chip active" } else { "queue-src-chip" };
                                                        rsx! {
                                                            button {
                                                                class: "{c_cls}",
                                                                onclick: move |_| {
                                                                    let (y, s, a) = queue_source_filter();
                                                                    if y && !s && !a { return; }
                                                                    queue_source_filter.set((!y, s, a));
                                                                },
                                                                span { style: "color:#ff4e6b;display:flex;", SvgIcon { path_html: ICON_YOUTUBE, size: 11 } }
                                                                span { "YouTube ({cnt_yt})" }
                                                            }
                                                        }
                                                    }
                                                }
                                                if cnt_sc > 0 {
                                                    {
                                                        let c_cls = if flt_sc { "queue-src-chip active" } else { "queue-src-chip" };
                                                        rsx! {
                                                            button {
                                                                class: "{c_cls}",
                                                                onclick: move |_| {
                                                                    let (y, s, a) = queue_source_filter();
                                                                    if !y && s && !a { return; }
                                                                    queue_source_filter.set((y, !s, a));
                                                                },
                                                                span { style: "color:#fb923c;display:flex;", SvgIcon { path_html: ICON_SOUNDCLOUD, size: 11 } }
                                                                span { "SoundCloud ({cnt_sc})" }
                                                            }
                                                        }
                                                    }
                                                }
                                                if cnt_aud > 0 {
                                                    {
                                                        let c_cls = if flt_aud { "queue-src-chip active" } else { "queue-src-chip" };
                                                        rsx! {
                                                            button {
                                                                class: "{c_cls}",
                                                                onclick: move |_| {
                                                                    let (y, s, a) = queue_source_filter();
                                                                    if !y && !s && a { return; }
                                                                    queue_source_filter.set((y, s, !a));
                                                                },
                                                                span { style: "color:#e4e4e7;display:flex;", SvgIcon { path_html: ICON_AUDIUS, size: 11 } }
                                                                span { "Audius ({cnt_aud})" }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        if filtered_upcoming.is_empty() {
                                            p { style: "color:var(--text-muted);font-size:12px;",
                                                {if vi { "Chưa có bài hát kế tiếp." } else { "No upcoming tracks in queue." }}
                                            }
                                        } else {
                                            div {
                                                style: "display:flex;flex-direction:column;gap:4px;",
                                                for (up_pos, orig_idx, tr) in filtered_upcoming.iter().cloned() {
                                                    {
                                                        let list_click = q_all.clone();
                                                        let mut play_fn = play_track_now.clone();
                                                        let is_q_drag = drag_queue_from() == Some(orig_idx);
                                                        let is_q_over = drag_queue_over() == Some(orig_idx) && drag_queue_from().is_some() && !is_q_drag;
                                                        let q_row_cls = if is_q_over {
                                                            "track-row drag-over-row"
                                                        } else if is_q_drag {
                                                            "track-row dragging-row"
                                                        } else {
                                                            "track-row"
                                                        };
                                                        let up_target = up_pos.checked_sub(1).and_then(|p| upcoming_entries.get(p)).map(|(i, _)| *i);
                                                        let dn_target = upcoming_entries.get(up_pos + 1).map(|(i, _)| *i);
                                                        rsx! {
                                                            div {
                                                                key: "q_{tr.id}_{orig_idx}",
                                                                class: "{q_row_cls}",
                                                                onmouseenter: move |_| {
                                                                    if drag_queue_from().is_some() {
                                                                        drag_queue_over.set(Some(orig_idx));
                                                                    }
                                                                },
                                                                onmouseup: move |_| {
                                                                    if let Some(from_idx) = drag_queue_from() {
                                                                        if from_idx != orig_idx {
                                                                            queue.write().move_track(from_idx, orig_idx);
                                                                        }
                                                                    }
                                                                    drag_queue_from.set(None);
                                                                    drag_queue_over.set(None);
                                                                },
                                                                span {
                                                                    class: "drag-handle",
                                                                    title: if vi { "Kéo để đổi thứ tự" } else { "Drag to reorder" },
                                                                    onmousedown: move |e| {
                                                                        e.stop_propagation();
                                                                        drag_queue_from.set(Some(orig_idx));
                                                                        drag_queue_over.set(Some(orig_idx));
                                                                    },
                                                                    SvgIcon { path_html: ICON_GRIP_VERTICAL, size: 12 }
                                                                }
                                                                button {
                                                                    class: "track-row-main",
                                                                    onclick: move |_| {
                                                                        if let Some(picked) = queue.write().set_queue_and_play(list_click.clone(), orig_idx) {
                                                                            play_fn(picked);
                                                                        }
                                                                    },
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
                                                                if let Some(t_up) = up_target {
                                                                    button {
                                                                        class: "ghost-icon-btn",
                                                                        style: "width:20px;height:20px;",
                                                                        title: if vi { "Đưa lên trên" } else { "Move up" },
                                                                        onclick: move |_| { queue.write().move_track(orig_idx, t_up); },
                                                                        SvgIcon { path_html: ICON_CHEVRON_UP, size: 11 }
                                                                    }
                                                                }
                                                                if let Some(t_dn) = dn_target {
                                                                    button {
                                                                        class: "ghost-icon-btn",
                                                                        style: "width:20px;height:20px;",
                                                                        title: if vi { "Đưa xuống dưới" } else { "Move down" },
                                                                        onclick: move |_| { queue.write().move_track(orig_idx, t_dn); },
                                                                        SvgIcon { path_html: ICON_CHEVRON_DOWN, size: 11 }
                                                                    }
                                                                }
                                                                button {
                                                                    class: "ghost-icon-btn",
                                                                    style: "width:22px;height:22px;color:#fb7185;",
                                                                    title: if vi { "Xóa khỏi hàng đợi" } else { "Remove" },
                                                                    onclick: move |_| queue.write().remove_at(orig_idx),
                                                                    SvgIcon { path_html: ICON_CLOSE, size: 12 }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // 3. SMART DJ UP NEXT
                                    if mode_now != "off" {
                                        div {
                                            class: "queue-rec-section",
                                            div {
                                                class: "queue-rec-heading",
                                                div {
                                                    style: "display:flex;align-items:center;gap:6px;",
                                                    span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_SPARKLES, size: 12 } }
                                                    span { {if vi { "Smart DJ gợi ý bài tiếp theo" } else { "Smart DJ Up Next" }} }
                                                }
                                                if !sdj_picks_now.is_empty() {
                                                    {
                                                        let picks_all = sdj_picks_now.clone();
                                                        rsx! {
                                                            button {
                                                                class: "settings-btn-sec",
                                                                style: "padding:2px 8px;font-size:10px;text-transform:none;",
                                                                onclick: move |_| {
                                                                    let mut added_cnt = 0usize;
                                                                    {
                                                                        let mut q = queue.write();
                                                                        for rec in &picks_all {
                                                                            if q.enqueue(rec.track.clone()) {
                                                                                added_cnt += 1;
                                                                            }
                                                                        }
                                                                    }
                                                                    status_note.set(if vi {
                                                                        format!("Đã thêm {added_cnt} bài gợi ý vào hàng đợi")
                                                                    } else {
                                                                        format!("Added {added_cnt} Smart DJ picks to queue")
                                                                    });
                                                                },
                                                                {if vi { "+ Thêm tất cả" } else { "+ Add All" }}
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                            if sdj_picks_now.is_empty() {
                                                p { style: "color:var(--text-muted);font-size:11.5px;",
                                                    {if vi { "Chưa có gợi ý phù hợp — bấm Làm mới để quét lại." } else { "No picks yet — click Refresh to update." }}
                                                }
                                            } else {
                                                for (r_idx, rec) in sdj_picks_now.iter().enumerate() {
                                                    {
                                                        let rec_track = rec.track.clone();
                                                        let rec_add = rec.track.clone();
                                                        let mut p_rec = play_track_now.clone();
                                                        let add_tip = if vi { "Thêm vào hàng đợi" } else { "Add to queue" };
                                                        let rec_sub = format!("{} • {}", rec.track.artist, rec.reason);
                                                        let rec_pct = format!("{:.0}%", rec.match_score);
                                                        rsx! {
                                                            div {
                                                                key: "sdj_q_{rec.track.id}_{r_idx}",
                                                                class: "track-row",
                                                                button {
                                                                    class: "track-row-main",
                                                                    onclick: move |_| {
                                                                        let chosen = rec_track.clone();
                                                                        {
                                                                            let mut q = queue.write();
                                                                            q.tracks.retain(|x| x.id != chosen.id);
                                                                            q.tracks.push(chosen.clone());
                                                                            q.current_index = Some(q.tracks.len().saturating_sub(1));
                                                                        }
                                                                        p_rec(chosen);
                                                                    },
                                                                    div {
                                                                        class: "track-cover",
                                                                        if let Some(ref cov) = rec.track.cover_art {
                                                                            img { src: "{cov}" }
                                                                        } else {
                                                                            SvgIcon { path_html: ICON_MUSIC, size: 14 }
                                                                        }
                                                                    }
                                                                    div {
                                                                        class: "track-meta",
                                                                        div { class: "track-title", "{rec.track.title}" }
                                                                        div { class: "track-artist", "{rec_sub}" }
                                                                    }
                                                                    span { class: "smartdj-match-pill", "{rec_pct}" }
                                                                }
                                                                button {
                                                                    class: "ghost-icon-btn",
                                                                    style: "width:24px;height:24px;",
                                                                    title: "{add_tip}",
                                                                    onclick: move |_| {
                                                                        let tr_title = rec_add.title.clone();
                                                                        let added = queue.write().enqueue(rec_add.clone());
                                                                        if added {
                                                                            status_note.set(if vi {
                                                                                format!("Đã thêm vào hàng đợi: {tr_title}")
                                                                            } else {
                                                                                format!("Added to queue: {tr_title}")
                                                                            });
                                                                        } else {
                                                                            status_note.set(if vi {
                                                                                format!("Bài này đã có trong hàng đợi: {tr_title}")
                                                                            } else {
                                                                                format!("Already in queue: {tr_title}")
                                                                            });
                                                                        }
                                                                    },
                                                                    SvgIcon { path_html: ICON_PLUS, size: 12 }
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
                                span { style: "font-size:11px;font-variant-numeric:tabular-nums;color:var(--accent);min-width:44px;text-align:center;", "{lyric_offset():+.1}s" }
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
                                            let t_dur = if tr.duration_secs > 0 { Some(tr.duration_secs) } else { let d = duration().round() as u64; if d > 0 { Some(d) } else { None } };
                                            spawn(async move {
                                                match fetch_lyrics_native(&t_n, &a_n, t_dur).await {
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
                                    onclick: { let mut cb = handle_prev.clone(); move |_| cb() },
                                    SvgIcon { path_html: ICON_SKIP_BACK, size: 17 }
                                }
                                button {
                                    class: "circle-play-btn",
                                    onclick: { let mut cb = handle_toggle_play.clone(); move |_| cb() },
                                    SvgIcon { path_html: if is_playing() { ICON_PAUSE } else { ICON_PLAY }, size: 17 }
                                }
                                button {
                                    class: "ghost-icon-btn",
                                    onclick: { let mut cb = handle_next.clone(); move |_| cb() },
                                    SvgIcon { path_html: ICON_SKIP_FORWARD, size: 17 }
                                }
                            }
                            span { class: "time-label", style: "text-align:right;", "{format_duration(duration())}" }
                        }
                    }
                }
            }

            // Full 2-Column 10-Band Equalizer & Audio FX Studio (EqualizerModal.tsx exact parity)
            if show_eq_modal() {
                {
                    let is_eq_on = eq_enabled();
                    let cur_gains = eq_gains();
                    let cur_rate = playback_rate();
                    let fx_now = eq_fx_preset();
                    let preset_id_now = eq_preset();
                    let custom_list = eq_custom_presets();
                    let active_preset_title = custom_list
                        .iter()
                        .find(|(nm, _)| *nm == preset_id_now)
                        .map(|(nm, _)| nm.clone())
                        .or_else(|| EQ_PRESETS.iter().find(|(id, _, _)| *id == preset_id_now).map(|(_, l, _)| (*l).to_string()))
                        .unwrap_or_else(|| if vi { "Tùy chỉnh".to_string() } else { "Custom".to_string() });
                    let (curve_stroke, curve_fill, curve_pts) = build_eq_curve_svg_paths(&cur_gains, is_eq_on);
                    let src_status_kind = cur_track.as_ref().map(|t| &t.source);
                    let src_dot_cls = match src_status_kind {
                        Some(TrackSource::YouTube) => "background:#fbbf24;",
                        Some(TrackSource::Local | TrackSource::Audius) => "background:#34d399;",
                        _ => "background:#71717a;",
                    };
                    let src_status_txt = match src_status_kind {
                        Some(TrackSource::YouTube) => if vi {
                            "YouTube Iframe không hỗ trợ EQ — phát Audius hoặc nhạc máy để dùng EQ.".to_string()
                        } else {
                            "YouTube iframe bypasses Web Audio — play Audius or local audio for EQ.".to_string()
                        },
                        Some(TrackSource::Local | TrackSource::Audius) => format!(
                            "{}: {}",
                            if vi { "Đang xử lý âm thanh trực tiếp" } else { "Realtime DSP active" },
                            cur_track.as_ref().map(|t| t.title.as_str()).unwrap_or("")
                        ),
                        _ => if vi {
                            "Chọn bài từ thư viện máy hoặc Audius để nghe rõ hiệu ứng EQ.".to_string()
                        } else {
                            "Play local or Audius tracks to hear live EQ filtering.".to_string()
                        },
                    };
                    let eq_toggle_cls = if is_eq_on { "eq-seg-btn active" } else { "eq-seg-btn" };
                    let eq_toggle_lbl = if is_eq_on {
                        if vi { "EQ: Bật" } else { "EQ: On" }
                    } else if vi {
                        "EQ: Tắt"
                    } else {
                        "EQ: Off"
                    };
                    let cf_now = crossfade_secs();
                    let sleep_rem = sleep_timer_end_ms().map(|end_ms| {
                        let rem_s = end_ms.saturating_sub(now_millis()) / 1000;
                        format!("{}:{:02}", rem_s / 60, rem_s % 60)
                    });
                    let svc_eq_cf = svc.clone();
                    let svc_eq_save = svc.clone();
                    let svc_eq_del = svc.clone();
                    let speed_pct_txt = format!("{:.2}x", cur_rate);
                    let speed_label = match fx_now.as_str() {
                        "nightcore" => "Nightcore",
                        "slowed" => "Slowed",
                        _ => if vi { "Chuẩn" } else { "Normal" },
                    };
                    let curve_stroke_color = if is_eq_on { "var(--accent)".to_string() } else { "#52525b".to_string() };
                    rsx! {
                        div {
                            class: "eq-modal-backdrop",
                            onclick: move |_| show_eq_modal.set(false),
                            div {
                                class: "eq-modal-studio",
                                onclick: move |e| e.stop_propagation(),

                                // Studio Header
                                div {
                                    class: "eq-studio-head",
                                    div {
                                        style: "display:flex;align-items:center;gap:10px;min-width:0;",
                                        span { style: "font-size:14px;font-weight:700;", {if vi { "Âm thanh & Equalizer" } else { "Audio & Equalizer" }} }
                                        span { class: "badge-pill", "{active_preset_title}" }
                                    }
                                    div {
                                        style: "display:flex;align-items:center;gap:8px;",
                                        button {
                                            class: "{eq_toggle_cls}",
                                            onclick: move |_| {
                                                let next = !eq_enabled();
                                                eq_enabled.set(next);
                                                apply_eq_to_webview(next, eq_gains());
                                            },
                                            "{eq_toggle_lbl}"
                                        }
                                        button {
                                            class: "eq-seg-btn",
                                            style: "display:inline-flex;align-items:center;gap:5px;",
                                            onclick: move |_| {
                                                eq_enabled.set(true);
                                                eq_preset.set("flat".to_string());
                                                eq_gains.set([0.0; 10]);
                                                eq_fx_preset.set("normal".to_string());
                                                playback_rate.set(1.0);
                                                apply_eq_to_webview(true, [0.0; 10]);
                                                let _ = document::eval("window.__spytifyPlayer && window.__spytifyPlayer.setPlaybackRate(1.0);");
                                            },
                                            SvgIcon { path_html: ICON_ROTATE_CCW, size: 13 }
                                            span { {if vi { "Đặt lại" } else { "Reset" }} }
                                        }
                                        button {
                                            class: "ghost-icon-btn",
                                            onclick: move |_| show_eq_modal.set(false),
                                            SvgIcon { path_html: ICON_CLOSE, size: 15 }
                                        }
                                    }
                                }

                                // 2-Column Studio Body (5/12 Left + 7/12 Right)
                                div {
                                    class: "eq-studio-body",

                                    // LEFT COLUMN: Source status, Presets, Crossfade, Sleep Timer, Playback Speed
                                    div {
                                        class: "eq-studio-col",

                                        div {
                                            class: "eq-surface-card",
                                            style: "flex-direction:row;align-items:center;gap:8px;padding:9px 12px;",
                                            span { style: "width:7px;height:7px;border-radius:50%;flex-shrink:0;{src_dot_cls}" }
                                            span { style: "font-size:11.5px;color:#d4d4d8;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "{src_status_txt}" }
                                        }

                                        // Presets Card
                                        div {
                                            class: "eq-surface-card",
                                            div {
                                                style: "display:flex;align-items:center;justify-content:space-between;gap:8px;",
                                                span { style: "font-size:12px;font-weight:700;", {if vi { "Cấu hình âm thanh" } else { "Sound Presets" }} }
                                                button {
                                                    class: if eq_saving_custom() { "eq-seg-btn active" } else { "eq-seg-btn" },
                                                    onclick: move |_| eq_saving_custom.set(!eq_saving_custom()),
                                                    {if vi { "Lưu mới" } else { "Save" }}
                                                }
                                            }
                                            if eq_saving_custom() {
                                                div {
                                                    style: "display:flex;gap:6px;align-items:center;",
                                                    input {
                                                        class: "plain-input",
                                                        style: "height:30px;font-size:12px;",
                                                        placeholder: if vi { "Tên cấu hình..." } else { "Preset name..." },
                                                        value: "{eq_new_preset_name()}",
                                                        oninput: move |e| eq_new_preset_name.set(e.value()),
                                                    }
                                                    button {
                                                        class: "eq-seg-btn active",
                                                        onclick: move |_| {
                                                            let nm = eq_new_preset_name().trim().to_string();
                                                            if nm.is_empty() { return; }
                                                            let g_now = eq_gains();
                                                            let mut next_custom = eq_custom_presets();
                                                            next_custom.retain(|(x, _)| x != &nm);
                                                            next_custom.push((nm.clone(), g_now));
                                                            if let Some(ref db) = svc_eq_save.db {
                                                                if let Ok(json) = serde_json::to_string(&next_custom) {
                                                                    let _ = db.kv_set("ferrum_prefs", "ferrum_eq_custom_presets", &json);
                                                                }
                                                            }
                                                            eq_custom_presets.set(next_custom);
                                                            eq_preset.set(nm);
                                                            eq_saving_custom.set(false);
                                                            eq_new_preset_name.set(String::new());
                                                        },
                                                        {if vi { "Lưu" } else { "Save" }}
                                                    }
                                                }
                                            }
                                            div {
                                                class: "eq-presets-scroll",
                                                for (cnm, cgains) in custom_list.iter() {
                                                    {
                                                        let is_sel = preset_id_now == *cnm;
                                                        let p_cls = if is_sel { "eq-seg-btn active" } else { "eq-seg-btn" };
                                                        let nm_sel = cnm.clone();
                                                        let nm_del = cnm.clone();
                                                        let cg = *cgains;
                                                        let db_d = svc_eq_del.db.clone();
                                                        rsx! {
                                                            div {
                                                                key: "ceq_{cnm}",
                                                                class: "{p_cls}",
                                                                style: "display:inline-flex;align-items:center;gap:5px;cursor:pointer;",
                                                                onclick: move |_| {
                                                                    eq_enabled.set(true);
                                                                    eq_preset.set(nm_sel.clone());
                                                                    eq_gains.set(cg);
                                                                    apply_eq_to_webview(true, cg);
                                                                },
                                                                span { "{cnm}" }
                                                                span {
                                                                    style: "opacity:0.7;font-size:10px;",
                                                                    onclick: move |e| {
                                                                        e.stop_propagation();
                                                                        let mut next_c = eq_custom_presets();
                                                                        next_c.retain(|(x, _)| x != &nm_del);
                                                                        if let Some(ref db) = db_d {
                                                                            if let Ok(json) = serde_json::to_string(&next_c) {
                                                                                let _ = db.kv_set("ferrum_prefs", "ferrum_eq_custom_presets", &json);
                                                                            }
                                                                        }
                                                                        eq_custom_presets.set(next_c);
                                                                    },
                                                                    "✕"
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                                for (pid, plabel, pgains) in EQ_PRESETS {
                                                    {
                                                        let is_p = preset_id_now == *pid;
                                                        let p_cls = if is_p { "eq-seg-btn active" } else { "eq-seg-btn" };
                                                        let pid_s = (*pid).to_string();
                                                        let g_arr = *pgains;
                                                        rsx! {
                                                            button {
                                                                key: "eqp_{pid}",
                                                                class: "{p_cls}",
                                                                style: "display:inline-flex;align-items:center;gap:4px;",
                                                                onclick: move |_| {
                                                                    eq_enabled.set(true);
                                                                    eq_preset.set(pid_s.clone());
                                                                    eq_gains.set(g_arr);
                                                                    apply_eq_to_webview(true, g_arr);
                                                                },
                                                                if is_p {
                                                                    SvgIcon { path_html: ICON_CHECK, size: 11 }
                                                                }
                                                                span { "{plabel}" }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        // Crossfade Card (5-grid)
                                        div {
                                            class: "eq-surface-card",
                                            div {
                                                style: "display:flex;align-items:center;justify-content:space-between;",
                                                span { style: "font-size:12px;font-weight:700;", {if vi { "Chuyển bài mượt" } else { "Crossfade" }} }
                                                span { style: "font-size:11.5px;color:var(--text-muted);font-variant-numeric:tabular-nums;",
                                                    {if cf_now > 0 { format!("{cf_now}s") } else if vi { "Tắt".to_string() } else { "Off".to_string() }}
                                                }
                                            }
                                            div {
                                                style: "display:grid;grid-template-columns:repeat(5,1fr);gap:6px;",
                                                for sec in [0u8, 3, 5, 8, 12] {
                                                    {
                                                        let is_cf = cf_now == sec;
                                                        let cf_cls = if is_cf { "eq-seg-btn active" } else { "eq-seg-btn" };
                                                        let db_c = svc_eq_cf.db.clone();
                                                        let lbl = if sec == 0 {
                                                            if vi { "Tắt".to_string() } else { "Off".to_string() }
                                                        } else {
                                                            format!("{sec}s")
                                                        };
                                                        rsx! {
                                                            button {
                                                                key: "eq_cf_{sec}",
                                                                class: "{cf_cls}",
                                                                style: "text-align:center;",
                                                                onclick: move |_| {
                                                                    crossfade_secs.set(sec);
                                                                    if let Some(ref db) = db_c {
                                                                        let _ = db.kv_set("ferrum_prefs", "ferrum_crossfade", &sec.to_string());
                                                                    }
                                                                },
                                                                "{lbl}"
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        // Sleep Timer Card
                                        div {
                                            class: "eq-surface-card",
                                            div {
                                                style: "display:flex;align-items:center;justify-content:space-between;",
                                                span { style: "font-size:12px;font-weight:700;", {if vi { "Hẹn giờ tắt nhạc" } else { "Sleep Timer" }} }
                                                span { style: "font-size:11.5px;color:var(--text-muted);font-variant-numeric:tabular-nums;",
                                                    {sleep_rem.unwrap_or_else(|| if vi { "Tắt".to_string() } else { "Off".to_string() })}
                                                }
                                            }
                                            div {
                                                style: "display:grid;grid-template-columns:repeat(5,1fr);gap:5px;",
                                                button {
                                                    class: if sleep_timer_end_ms().is_none() { "eq-seg-btn active" } else { "eq-seg-btn" },
                                                    style: "text-align:center;",
                                                    onclick: move |_| sleep_timer_end_ms.set(None),
                                                    {if vi { "Tắt" } else { "Off" }}
                                                }
                                                for mins in [15u64, 30, 45, 60] {
                                                    button {
                                                        key: "slp_{mins}",
                                                        class: "eq-seg-btn",
                                                        style: "text-align:center;",
                                                        onclick: move |_| {
                                                            sleep_timer_end_ms.set(Some(now_millis() + mins * 60_000));
                                                            status_note.set(format!("Đã hẹn giờ tắt nhạc sau {mins} phút."));
                                                        },
                                                        "{mins}m"
                                                    }
                                                }
                                            }
                                        }

                                        // Playback Speed & Sound FX Card
                                        div {
                                            class: "eq-surface-card",
                                            style: "margin-top:auto;",
                                            div {
                                                style: "display:flex;align-items:center;justify-content:space-between;",
                                                span { style: "font-size:12px;font-weight:700;", {if vi { "Tốc độ phát" } else { "Playback Speed" }} }
                                                span { style: "font-size:11.5px;color:var(--text-muted);font-variant-numeric:tabular-nums;", "{speed_pct_txt} · {speed_label}" }
                                            }
                                            div {
                                                style: "display:grid;grid-template-columns:repeat(3,1fr);gap:6px;",
                                                for (fx_id, rate, fx_lbl) in [
                                                    ("normal", 1.0f32, if vi { "Chuẩn 1.0x" } else { "Normal 1.0x" }),
                                                    ("nightcore", 1.2f32, "Nightcore 1.2x"),
                                                    ("slowed", 0.85f32, "Slowed 0.85x"),
                                                ] {
                                                    {
                                                        let is_fx = fx_now == fx_id && (cur_rate - rate).abs() < 0.03;
                                                        let fx_cls = if is_fx { "eq-seg-btn active" } else { "eq-seg-btn" };
                                                        let fx_s = fx_id.to_string();
                                                        rsx! {
                                                            button {
                                                                key: "fx_{fx_id}",
                                                                class: "{fx_cls}",
                                                                style: "text-align:center;",
                                                                onclick: move |_| {
                                                                    playback_rate.set(rate);
                                                                    eq_fx_preset.set(fx_s.clone());
                                                                    let _ = document::eval(&format!("window.__spytifyPlayer && window.__spytifyPlayer.setPlaybackRate({rate});"));
                                                                },
                                                                "{fx_lbl}"
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                            div {
                                                style: "display:flex;align-items:center;gap:8px;padding-top:2px;",
                                                span { style: "font-size:10.5px;color:var(--text-muted);font-variant-numeric:tabular-nums;", "0.75x" }
                                                input {
                                                    r#type: "range",
                                                    class: "eq-slider-track",
                                                    min: "0.75",
                                                    max: "1.50",
                                                    step: "0.05",
                                                    value: "{cur_rate}",
                                                    oninput: move |e| {
                                                        if let Ok(val) = e.value().parse::<f32>() {
                                                            let clamped = val.clamp(0.75, 1.50);
                                                            playback_rate.set(clamped);
                                                            if (clamped - 1.0).abs() < 0.02 {
                                                                eq_fx_preset.set("normal".to_string());
                                                            } else if clamped > 1.0 {
                                                                eq_fx_preset.set("nightcore".to_string());
                                                            } else {
                                                                eq_fx_preset.set("slowed".to_string());
                                                            }
                                                            let _ = document::eval(&format!("window.__spytifyPlayer && window.__spytifyPlayer.setPlaybackRate({clamped:.2});"));
                                                        }
                                                    }
                                                }
                                                span { style: "font-size:10.5px;color:var(--text-muted);font-variant-numeric:tabular-nums;", "1.50x" }
                                            }
                                        }
                                    }

                                    // RIGHT COLUMN: SVG Frequency Response Curve + 10 Vertical Faders
                                    div {
                                        class: "eq-studio-col",

                                        div {
                                            class: "eq-curve-box",
                                            div {
                                                style: "display:flex;align-items:center;justify-content:space-between;padding:0 4px 4px;font-size:11px;color:var(--text-muted);",
                                                span { {if vi { "Đáp tuyến tần số" } else { "Frequency Response" }} }
                                                span { "{active_preset_title}" }
                                            }
                                            div {
                                                style: "position:relative;",
                                                svg {
                                                    view_box: "0 0 640 116",
                                                    width: "100%",
                                                    height: "116",
                                                    defs {
                                                        linearGradient {
                                                            id: "eqCurveGrad",
                                                            x1: "0", y1: "0", x2: "0", y2: "1",
                                                            stop { offset: "0%", stop_color: "{curve_stroke_color}", stop_opacity: "0.24" }
                                                            stop { offset: "100%", stop_color: "{curve_stroke_color}", stop_opacity: "0.0" }
                                                        }
                                                    }
                                                    line { x1: "0", y1: "29", x2: "640", y2: "29", stroke: "rgba(255,255,255,0.05)", stroke_width: "1" }
                                                    line { x1: "0", y1: "87", x2: "640", y2: "87", stroke: "rgba(255,255,255,0.05)", stroke_width: "1" }
                                                    line { x1: "0", y1: "58", x2: "640", y2: "58", stroke: "rgba(255,255,255,0.16)", stroke_width: "1", stroke_dasharray: "4 4" }
                                                    path { d: "{curve_fill}", fill: "url(#eqCurveGrad)" }
                                                    path { d: "{curve_stroke}", fill: "none", stroke: "{curve_stroke_color}", stroke_width: "2" }
                                                    for (p_idx, (px, py)) in curve_pts.iter().enumerate() {
                                                        circle {
                                                            key: "eq_pt_{p_idx}",
                                                            cx: "{px:.1}",
                                                            cy: "{py:.1}",
                                                            r: "3",
                                                            fill: "#0b0b0f",
                                                            stroke: "{curve_stroke_color}",
                                                            stroke_width: "1.8",
                                                        }
                                                    }
                                                }
                                                span { style: "position:absolute;top:4px;left:6px;font-size:10px;color:var(--text-muted);pointer-events:none;", "+15 dB" }
                                                span { style: "position:absolute;bottom:4px;left:6px;font-size:10px;color:var(--text-muted);pointer-events:none;", "-15 dB" }
                                            }
                                        }

                                        // 10 Tall Vertical Studio Faders (32Hz..16kHz)
                                        div {
                                            class: "eq-10band-panel",
                                            for idx in 0..10usize {
                                                {
                                                    let band_lbl = EQ_BAND_LABELS[idx];
                                                    let val_db = cur_gains[idx];
                                                    let db_txt = if val_db > 0.0 { format!("+{val_db:.0}") } else { format!("{val_db:.0}") };
                                                    let db_col = if val_db.abs() < 0.05 { "color:#71717a;" } else { "color:#f4f4f5;" };
                                                    let top_pct = ((15.0 - val_db) / 30.0 * 100.0).clamp(0.0, 100.0);
                                                    let fill_top = if val_db >= 0.0 { top_pct } else { 50.0 };
                                                    let fill_h = if val_db >= 0.0 { 50.0 - top_pct } else { top_pct - 50.0 };
                                                    let fill_style = if is_eq_on {
                                                        format!("top:{fill_top:.1}%;height:{fill_h:.1}%;")
                                                    } else {
                                                        format!("top:{fill_top:.1}%;height:{fill_h:.1}%;background:#52525b;")
                                                    };
                                                    let thumb_style = format!("top:{top_pct:.1}%;");
                                                    rsx! {
                                                        div {
                                                            key: "band10_{idx}",
                                                            class: "eq-fader-col",
                                                            span { style: "font-size:11px;font-weight:600;font-variant-numeric:tabular-nums;{db_col}", "{db_txt}" }
                                                            div {
                                                                class: "eq-fader-stage",
                                                                div {
                                                                    class: "eq-fader-rail",
                                                                    div { class: "eq-fader-fill", style: "{fill_style}" }
                                                                }
                                                                div { class: "eq-fader-zero-tick" }
                                                                div { class: "eq-fader-thumb", style: "{thumb_style}" }
                                                                input {
                                                                    r#type: "range",
                                                                    class: "eq-fader-input",
                                                                    min: "-15",
                                                                    max: "15",
                                                                    step: "0.5",
                                                                    value: "{val_db}",
                                                                    oninput: move |e| {
                                                                        if let Ok(v) = e.value().parse::<f32>() {
                                                                            eq_enabled.set(true);
                                                                            eq_preset.set("custom".to_string());
                                                                            let mut g = eq_gains();
                                                                            g[idx] = v.clamp(-15.0, 15.0);
                                                                            eq_gains.set(g);
                                                                            apply_eq_to_webview(true, g);
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                            span { style: "font-size:10px;font-variant-numeric:tabular-nums;color:var(--text-muted);", "{band_lbl}" }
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
            }

            // ── Bottom PlayerBar (Top Timeline & 2-Layer Slide Minimize) ────
            {
                let pb_shell_class = if is_player_minimized() { "playerbar-shell minimized" } else { "playerbar-shell" };
                let disc_style = if is_playing() { "color:var(--accent);display:flex;" } else { "color:#666677;display:flex;" };
                let disc_class = if is_playing() { "disc-spin" } else { "" };
                let mini_label = cur_track
                    .as_ref()
                    .map(|t| format!("{} — {}", t.title, t.artist))
                    .unwrap_or_else(|| if vi { "Chưa phát bài hát".to_string() } else { "No track playing".to_string() });
                let is_live_stream = cur_track.as_ref().map(|t| t.duration_secs == 0 && duration() <= 0.0).unwrap_or(false);
                let top_seek_pct = if is_live_stream { 100.0 } else { seek_pct };
                let yt_pill_class = if show_mv_pip() { "yt-stream-pill active" } else { "yt-stream-pill" };
                let shuf_class = if queue().is_shuffle { "transport-icon-btn active" } else { "transport-icon-btn" };
                let rep_class = if queue().repeat_mode != RepeatMode::Off { "transport-icon-btn active" } else { "transport-icon-btn" };
                let is_rep_one = queue().repeat_mode == RepeatMode::One;
                let handle_seek_top = handle_seek.clone();
                let handle_prev_pb = handle_prev.clone();
                let handle_toggle_pb = handle_toggle_play.clone();
                let handle_next_pb = handle_next.clone();
                rsx! {
                    footer {
                        class: "{pb_shell_class}",
                        "data-tour": "playerbar",

                        // Layer 1: Minimized Bar (slides down smoothly)
                        div {
                            class: "playerbar-minibar",
                            onclick: move |_| {
                                user_minimized_player.set(false);
                                is_player_minimized.set(false);
                            },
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

                        // Layer 2: Full PlayerBar with Top-Edge Timeline (NO bottom seekbar, NO soundwave)
                        div {
                            class: "playerbar-full",
                            div {
                                class: "playerbar-top-seek",
                                div {
                                    class: "playerbar-top-seek-fill",
                                    style: "width:{top_seek_pct}%;",
                                }
                                input {
                                    r#type: "range",
                                    class: "range-input-overlay",
                                    min: "0",
                                    max: "{cur_dur}",
                                    value: "{cur_pos}",
                                    oninput: handle_seek_top,
                                }
                            }

                            div {
                                class: "player-left",
                                div {
                                    class: "player-art",
                                    if let Some(ref cov) = cur_track.as_ref().and_then(|t| t.cover_art.clone()) {
                                        img { src: "{cov}" }
                                    } else {
                                        SvgIcon { path_html: ICON_MUSIC, size: 16 }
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
                                        let is_dl = downloaded_track_ids().contains(&tr.id);
                                        let is_dl_busy = downloading_track_id().as_deref() == Some(tr.id.as_str());
                                        let mut fav_fn = toggle_favorite.clone();
                                        let mut alb_fn = open_add_to_album.clone();
                                        let mut dl_fn = handle_download_track.clone();
                                        let tr_c = tr.clone();
                                        let tr_a = tr.clone();
                                        let tr_d = tr.clone();
                                        let show_dl = tr.source != TrackSource::Local;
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
                                            if show_dl {
                                                {
                                                    let dl_btn_class = if is_dl {
                                                        "ghost-icon-btn dl-active-btn"
                                                    } else if is_dl_busy {
                                                        "ghost-icon-btn active"
                                                    } else {
                                                        "ghost-icon-btn"
                                                    };
                                                    let dl_btn_title = if is_dl {
                                                        if vi { "Đã tải offline" } else { "Saved Offline" }
                                                    } else if vi {
                                                        "Tải về máy (Offline)"
                                                    } else {
                                                        "Download Offline"
                                                    };
                                                    rsx! {
                                                        button {
                                                            class: "{dl_btn_class}",
                                                            title: "{dl_btn_title}",
                                                            disabled: is_dl_busy,
                                                            onclick: move |_| dl_fn(tr_d.clone()),
                                                            SvgIcon { path_html: if is_dl { ICON_CHECK_CIRCLE } else { ICON_DOWNLOAD }, size: 15 }
                                                        }
                                                    }
                                                }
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
                                        onclick: { let mut cb = handle_prev_pb; move |_| cb() },
                                        SvgIcon { path_html: ICON_SKIP_BACK, size: 15 }
                                    }
                                    button {
                                        class: "circle-play-btn",
                                        onclick: { let mut cb = handle_toggle_pb; move |_| cb() },
                                        SvgIcon { path_html: if is_playing() { ICON_PAUSE } else { ICON_PLAY }, size: 15 }
                                    }
                                    button {
                                        class: "transport-icon-btn",
                                        title: "Bài tiếp",
                                        onclick: { let mut cb = handle_next_pb; move |_| cb() },
                                        SvgIcon { path_html: ICON_SKIP_FORWARD, size: 15 }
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
                                    div {
                                        class: "player-inline-time",
                                        span { class: "cur", "{format_duration(cur_pos)}" }
                                        span { "/" }
                                        if is_live_stream {
                                            span { style: "color:var(--accent);font-weight:700;", "LIVE" }
                                        } else {
                                            span { "{format_duration(duration())}" }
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
                                                let t_dur = if tr.duration_secs > 0 { Some(tr.duration_secs) } else { let d = duration().round() as u64; if d > 0 { Some(d) } else { None } };
                                                spawn(async move {
                                                    match fetch_lyrics_native(&t_n, &a_n, t_dur).await {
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
                                            ref_sdj_pb(None, false);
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
                                            if show_mv_pip() {
                                                span { class: "yt-live-dot" }
                                            }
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
                                    onclick: move |_| {
                                        user_minimized_player.set(true);
                                        is_player_minimized.set(true);
                                    },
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
                                                        persist_albums(&s_add.db, &active_user_id(), &w);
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
                                                    cover_art: tr_new.cover_art.clone(),
                                                    description: None,
                                                };
                                                let mut w = albums.write();
                                                w.insert(0, new_alb);
                                                persist_albums(&svc_a2.db, &active_user_id(), &w);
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
                                        {render_track_table(&mix_list, &cur_track, is_playing(), false, true, None, vi, &favorite_ids(), queue, downloading_track_id().as_deref(), &downloaded_track_ids(), play_track_now.clone(), toggle_favorite.clone(), open_add_to_album.clone(), handle_download_track.clone())}
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // WhatsNewModal (v1.3.2 parity)
            if show_whats_new() {
                div {
                    class: "eq-modal-backdrop",
                    onclick: move |_| show_whats_new.set(false),
                    div {
                        class: "eq-modal modal-card-lg",
                        onclick: move |e| e.stop_propagation(),
                        div {
                            class: "whatsnew-banner",
                            div {
                                style: "display:flex;align-items:center;gap:12px;",
                                div {
                                    class: "whatsnew-ico",
                                    style: "background:color-mix(in srgb, var(--accent) 18%, transparent);border:1px solid color-mix(in srgb, var(--accent) 45%, transparent);color:var(--accent);",
                                    SvgIcon { path_html: ICON_SPARKLES, size: 20 }
                                }
                                div {
                                    div {
                                        style: "display:flex;align-items:center;gap:8px;",
                                        span { class: "badge-pill badge-crimson", {if vi { "Bản cập nhật mới" } else { "What's New" }} }
                                        span { style: "font-size:11.5px;color:var(--text-muted);font-weight:600;", "v{CURRENT_FERRUM_VERSION}" }
                                    }
                                    h3 { style: "font-size:17px;font-weight:800;margin-top:4px;",
                                        {if vi { "Có gì mới trong Spytify Ferrum?" } else { "What's New in Spytify Ferrum" }}
                                    }
                                }
                            }
                            button {
                                class: "ghost-icon-btn",
                                onclick: move |_| show_whats_new.set(false),
                                SvgIcon { path_html: ICON_CLOSE, size: 15 }
                            }
                        }
                        div {
                            style: "display:flex;flex-direction:column;gap:8px;",
                            div {
                                class: "whatsnew-card",
                                div {
                                    class: "whatsnew-ico",
                                    style: "background:rgba(245,158,11,0.14);color:#fbbf24;",
                                    SvgIcon { path_html: ICON_SUN, size: 18 }
                                }
                                div {
                                    div { class: "whatsnew-tag", "Soft Light Mode • Eye Comfort" }
                                    div { style: "font-weight:700;font-size:13px;",
                                        {if vi { "Chế độ sáng tông kem dịu mắt & tương phản chuẩn" } else { "Soft Warm Paper Light Mode & High Contrast" }}
                                    }
                                    p { style: "font-size:12px;color:var(--text-secondary);margin-top:3px;",
                                        {if vi { "Bảng màu trắng kem (#ece9e2 / #f4f2ec) dịu mắt kết hợp giữ chữ trắng sắc nét trên toàn bộ nút tối và thẻ phương tiện." } else { "Warm off-white palette (#ece9e2 / #f4f2ec) with crisp contrast across dark controls and media tiles." }}
                                    }
                                }
                            }
                            div {
                                class: "whatsnew-card",
                                div {
                                    class: "whatsnew-ico",
                                    style: "background:rgba(255,42,85,0.14);color:#fb7185;",
                                    SvgIcon { path_html: ICON_USERS, size: 18 }
                                }
                                div {
                                    div { class: "whatsnew-tag", {if vi { "Spy Jam • Cộng đồng & Phòng thoại Discord" } else { "Spy Jam • Official Community & Voice Stage" }} }
                                    div { style: "font-weight:700;font-size:13px;",
                                        {if vi { "Cộng đồng Spytify, Phòng Thoại 4:3, Gọi DM & Lệnh /Bot" } else { "Official Spytify Server, Voice Stage, DM Call & Slash Commands" }}
                                    }
                                    p { style: "font-size:12px;color:var(--text-secondary);margin-top:3px;",
                                        {if vi { "Tích hợp máy chủ Cộng đồng Spytify, sân khấu phòng thoại Discord, gợi ý lệnh `/play /skip /loop` và gọi thoại 1-1." } else { "Includes Cộng đồng Spytify server, Discord-style voice stage, `/command` autocomplete, and 1-on-1 DM calls." }}
                                    }
                                }
                            }
                            div {
                                class: "whatsnew-card",
                                div {
                                    class: "whatsnew-ico",
                                    style: "background:rgba(34,211,238,0.14);color:#22d3ee;",
                                    SvgIcon { path_html: ICON_TV, size: 18 }
                                }
                                div {
                                    div { class: "whatsnew-tag", "YouTube MV PiP • Google OAuth • EQ Studio" }
                                    div { style: "font-weight:700;font-size:13px;",
                                        {if vi { "YT Stream kéo thả 4 góc, Google OAuth & EQ 10 băng tần" } else { "Draggable 4-Corner YT PiP, Google OAuth & 10-Band EQ" }}
                                    }
                                    p { style: "font-size:12px;color:var(--text-secondary);margin-top:3px;",
                                        {if vi { "Đăng nhập nhanh với Google PKCE, kéo thả video MV vào 4 góc màn hình và tinh chỉnh Equalizer 10 băng tần mượt mà." } else { "Instant Google PKCE sign-in, smooth draggable corner MV PiP, and 10-band studio Equalizer." }}
                                    }
                                }
                            }
                            div {
                                class: "whatsnew-card",
                                div {
                                    class: "whatsnew-ico",
                                    style: "background:rgba(16,185,129,0.14);color:#34d399;",
                                    SvgIcon { path_html: ICON_REPEAT, size: 18 }
                                }
                                div {
                                    div { class: "whatsnew-tag", "Repeat-One Crossfade • Album Tombstones" }
                                    div { style: "font-weight:700;font-size:13px;",
                                        {if vi { "Crossfade lặp lại 1 bài & đồng bộ xóa Album đa thiết bị" } else { "Equal-Power Repeat-One Crossfade & Album Tombstones" }}
                                    }
                                    p { style: "font-size:12px;color:var(--text-secondary);margin-top:3px;",
                                        {if vi { "Chuyển đoạn mượt khi bật Lặp 1 bài hoặc hết bài, chọn nhiều bài tạo Album và khóa xóa Album khỏi Supabase để tránh hồi sinh." } else { "Smooth equal-power fades across Repeat-One and next-track transitions, multi-track album builder, and cloud album DELETE tombstones." }}
                                    }
                                }
                            }
                        }
                        div {
                            style: "display:flex;justify-content:flex-end;padding-top:4px;",
                            button {
                                class: "btn-primary-cta",
                                style: "padding:9px 20px;font-size:12.5px;",
                                onclick: move |_| show_whats_new.set(false),
                                {if vi { "Bắt đầu trải nghiệm" } else { "Got It" }}
                            }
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
                                                cover_art: None,
                                                description: None,
                                            };
                                            let aid = alb.id.clone();
                                            let mut w = albums.write();
                                            w.insert(0, alb);
                                            selected_album_id.set(Some(aid));
                                            persist_albums(&svc_create_alb.db, &active_user_id(), &w);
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

            // Multi-Select CreateAlbumFromSelectionModal
            if show_curate_album_modal() {
                {
                    let svc_curate = svc.clone();
                    let mut avail_tracks: Vec<Track> = Vec::new();
                    let mut seen_ids = HashSet::new();
                    for tr in local_tracks()
                        .into_iter()
                        .chain(favorites().into_iter())
                        .chain(history_tracks().into_iter())
                        .chain(albums().into_iter().flat_map(|a| a.tracks.into_iter()))
                    {
                        if seen_ids.insert(tr.id.clone()) {
                            avail_tracks.push(tr);
                        }
                    }
                    let q_cur = curate_album_search().trim().to_lowercase();
                    let filtered_avail: Vec<Track> = if q_cur.is_empty() {
                        avail_tracks.clone()
                    } else {
                        avail_tracks
                            .iter()
                            .filter(|t| {
                                t.title.to_lowercase().contains(&q_cur)
                                    || t.artist.to_lowercase().contains(&q_cur)
                            })
                            .cloned()
                            .collect()
                    };
                    let sel_set = curate_selected_ids();
                    let sel_count = sel_set.len();
                    let all_filtered_ids: Vec<String> = filtered_avail.iter().map(|t| t.id.clone()).collect();
                    let chosen_pool = avail_tracks;
                    let can_submit = !curate_album_title().trim().is_empty() && sel_count > 0;
                    rsx! {
                        div {
                            class: "eq-modal-backdrop",
                            onclick: move |_| show_curate_album_modal.set(false),
                            div {
                                class: "eq-modal modal-card-lg",
                                onclick: move |e| e.stop_propagation(),
                                div {
                                    style: "display:flex;align-items:center;justify-content:space-between;",
                                    div {
                                        style: "display:flex;align-items:center;gap:10px;",
                                        span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_FOLDER_PLUS, size: 18 } }
                                        div {
                                            h3 { style: "font-size:15px;font-weight:700;",
                                                {if vi { "Tạo Album từ thư viện" } else { "Create Album from Selection" }}
                                            }
                                            div { style: "font-size:11px;color:var(--text-muted);",
                                                {if vi { format!("Đã chọn {sel_count} bài hát") } else { format!("{sel_count} tracks selected") }}
                                            }
                                        }
                                    }
                                    button {
                                        class: "ghost-icon-btn",
                                        onclick: move |_| show_curate_album_modal.set(false),
                                        SvgIcon { path_html: ICON_CLOSE, size: 15 }
                                    }
                                }
                                div {
                                    style: "display:grid;grid-template-columns:1fr 1fr;gap:8px;",
                                    input {
                                        class: "plain-input",
                                        placeholder: if vi { "Tên Album mới..." } else { "Album title..." },
                                        value: "{curate_album_title()}",
                                        oninput: move |e| curate_album_title.set(e.value()),
                                    }
                                    input {
                                        class: "plain-input",
                                        placeholder: if vi { "Mô tả ngắn (tuỳ chọn)..." } else { "Short description (optional)..." },
                                        value: "{curate_album_desc()}",
                                        oninput: move |e| curate_album_desc.set(e.value()),
                                    }
                                }
                                div {
                                    style: "display:flex;align-items:center;justify-content:space-between;gap:8px;flex-wrap:wrap;",
                                    input {
                                        class: "plain-input",
                                        style: "flex:1;min-width:160px;",
                                        placeholder: if vi { "Lọc nhanh theo tên bài hoặc nghệ sĩ..." } else { "Filter tracks by title or artist..." },
                                        value: "{curate_album_search()}",
                                        oninput: move |e| curate_album_search.set(e.value()),
                                    }
                                    div {
                                        style: "display:flex;gap:6px;",
                                        button {
                                            class: "settings-btn-sec",
                                            onclick: move |_| {
                                                let mut w = curate_selected_ids.write();
                                                for id in all_filtered_ids.iter() {
                                                    w.insert(id.clone());
                                                }
                                            },
                                            {if vi { "Chọn tất cả" } else { "Select all" }}
                                        }
                                        button {
                                            class: "settings-btn-sec",
                                            onclick: move |_| curate_selected_ids.write().clear(),
                                            {if vi { "Bỏ chọn" } else { "Clear" }}
                                        }
                                    }
                                }
                                div {
                                    class: "curate-track-list",
                                    if filtered_avail.is_empty() {
                                        p { style: "color:var(--text-muted);font-size:12px;padding:12px;",
                                            {if vi { "Chưa có bài hát phù hợp trong thư viện." } else { "No matching tracks found in library." }}
                                        }
                                    }
                                    for tr in filtered_avail.iter() {
                                        {
                                            let is_sel = sel_set.contains(&tr.id);
                                            let row_cls = if is_sel { "curate-track-row selected" } else { "curate-track-row" };
                                            let tid = tr.id.clone();
                                            let dur_lbl = format_duration(tr.duration_secs as f64);
                                            rsx! {
                                                button {
                                                    key: "cur_{tr.id}",
                                                    class: "{row_cls}",
                                                    onclick: move |_| {
                                                        let mut w = curate_selected_ids.write();
                                                        if !w.remove(&tid) {
                                                            w.insert(tid.clone());
                                                        }
                                                    },
                                                    span {
                                                        class: "curate-check-box",
                                                        if is_sel {
                                                            SvgIcon { path_html: ICON_CHECK, size: 12 }
                                                        }
                                                    }
                                                    div {
                                                        style: "min-width:0;flex:1;",
                                                        div { style: "font-size:12.5px;font-weight:600;color:var(--text-primary);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "{tr.title}" }
                                                        div { style: "font-size:11px;color:var(--text-muted);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "{tr.artist}" }
                                                    }
                                                    if tr.duration_secs > 0 {
                                                        span { style: "font-size:11px;color:var(--text-muted);font-variant-numeric:tabular-nums;flex-shrink:0;", "{dur_lbl}" }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                div {
                                    style: "display:flex;justify-content:flex-end;gap:8px;padding-top:4px;",
                                    button {
                                        class: "btn-secondary-pill",
                                        onclick: move |_| show_curate_album_modal.set(false),
                                        {if vi { "Hủy" } else { "Cancel" }}
                                    }
                                    button {
                                        class: "btn-primary-cta",
                                        style: "padding:8px 16px;font-size:12px;",
                                        disabled: !can_submit,
                                        onclick: move |_| {
                                            let title = curate_album_title().trim().to_string();
                                            let sel_now = curate_selected_ids();
                                            if title.is_empty() || sel_now.is_empty() {
                                                return;
                                            }
                                            let desc_t = curate_album_desc().trim().to_string();
                                            let picked: Vec<Track> = chosen_pool
                                                .iter()
                                                .filter(|t| sel_now.contains(&t.id))
                                                .cloned()
                                                .collect();
                                            let alb = FerrumAlbum {
                                                id: format!("alb_{}", &Uuid::new_v4().simple().to_string()[..8]),
                                                title,
                                                tracks: picked,
                                                cover_art: None,
                                                description: if desc_t.is_empty() { None } else { Some(desc_t) },
                                            };
                                            let aid = alb.id.clone();
                                            let mut w = albums.write();
                                            w.insert(0, alb);
                                            selected_album_id.set(Some(aid));
                                            persist_albums(&svc_curate.db, &active_user_id(), &w);
                                            show_curate_album_modal.set(false);
                                        },
                                        SvgIcon { path_html: ICON_PLUS, size: 14 }
                                        span { {if vi { format!("Tạo Album ({sel_count})") } else { format!("Create ({sel_count})") }} }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Fullscreen Chat Image Lightbox
            if let Some(ref lb_img) = lightbox_image_url() {
                div {
                    class: "chat-lightbox-backdrop",
                    onclick: move |_| lightbox_image_url.set(None),
                    button {
                        class: "ghost-icon-btn",
                        style: "position:fixed;top:20px;right:20px;width:36px;height:36px;background:rgba(255,255,255,0.1);color:#fff;",
                        onclick: move |_| lightbox_image_url.set(None),
                        SvgIcon { path_html: ICON_CLOSE, size: 18 }
                    }
                    img {
                        class: "chat-lightbox-img",
                        src: "{lb_img}",
                        onclick: move |e| e.stop_propagation(),
                    }
                }
            }

            // CreateServerModal
            if show_create_server_modal() {
                {
                    let svc_create_srv = svc.clone();
                    let preview_raw = new_server_name();
                    let preview_title = if preview_raw.trim().is_empty() {
                        if vi { "Tên Máy Chủ".to_string() } else { "Server Name".to_string() }
                    } else {
                        preview_raw.trim().to_string()
                    };
                    let preview_abbr: String = preview_raw
                        .split_whitespace()
                        .take(2)
                        .filter_map(|w| w.chars().next())
                        .collect::<String>()
                        .to_uppercase();
                    let preview_abbr = if preview_abbr.is_empty() { "SJ".to_string() } else { preview_abbr };
                    let mut submit_srv = move || {
                        let name = new_server_name().trim().to_string();
                        if name.is_empty() { return; }
                        new_server_name.set(String::new());
                        show_create_server_modal.set(false);
                        spyjam_friends_mode.set(false);
                        let s = svc_create_srv.clone();
                        spawn(async move {
                            let created = match create_cloud_server(s.cloud_cfg.clone(), s.user_id.clone(), name.clone()).await {
                                Ok(srv) => srv,
                                Err(_) => {
                                    let suffix = &Uuid::new_v4().simple().to_string()[..10];
                                    SpyJamServer {
                                        id: format!("srv_{suffix}"),
                                        name,
                                        owner_id: s.user_id.clone(),
                                        channels: vec![
                                            SpyJamChannel {
                                                id: format!("ch_general_{suffix}"),
                                                name: "general".to_string(),
                                                kind: "text".to_string(),
                                            },
                                            SpyJamChannel {
                                                id: format!("ch_voice_{suffix}"),
                                                name: "Voice Lounge".to_string(),
                                                kind: "voice".to_string(),
                                            },
                                        ],
                                        member_ids: vec![s.user_id.clone()],
                                    }
                                }
                            };
                            let sid = created.id.clone();
                            let cid = created.channels.first().map(|c| c.id.clone());
                            spyjam_servers.write().insert(0, created);
                            selected_server_id.set(Some(sid.clone()));
                            selected_channel_id.set(cid);
                            spyjam_messages.set(Vec::new());
                            if let Some(ref rt) = s.rt_handle {
                                rt.set_active_server(sid);
                            }
                        });
                    };
                    let mut submit_srv_btn = submit_srv.clone();
                    rsx! {
                        div {
                            class: "eq-modal-backdrop",
                            onclick: move |_| show_create_server_modal.set(false),
                            div {
                                class: "eq-modal modal-card-sm",
                                onclick: move |e| e.stop_propagation(),
                                div {
                                    style: "display:flex;align-items:center;justify-content:space-between;",
                                    div {
                                        style: "display:flex;align-items:center;gap:10px;",
                                        span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_RADIO, size: 18 } }
                                        h3 { style: "font-size:15px;font-weight:700;", {if vi { "Tạo máy chủ mới" } else { "Create a Server" }} }
                                    }
                                    button {
                                        class: "ghost-icon-btn",
                                        onclick: move |_| show_create_server_modal.set(false),
                                        SvgIcon { path_html: ICON_CLOSE, size: 15 }
                                    }
                                }
                                div {
                                    class: "srv-preview-card",
                                    div {
                                        style: "width:44px;height:44px;border-radius:12px;background:#09090c;border:1.5px solid var(--accent);display:flex;align-items:center;justify-content:center;font-weight:800;font-size:15px;color:var(--accent);flex-shrink:0;",
                                        "{preview_abbr}"
                                    }
                                    div {
                                        style: "min-width:0;flex:1;",
                                        div {
                                            style: "display:flex;align-items:center;gap:6px;",
                                            span { style: "font-size:13.5px;font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "{preview_title}" }
                                            span { style: "font-size:10px;padding:1.5px 6px;border-radius:6px;background:rgba(255,255,255,0.08);color:var(--accent);font-weight:600;", {if vi { "Mới" } else { "New" }} }
                                        }
                                        p { style: "font-size:11px;color:var(--text-muted);margin-top:2px;", {if vi { "Trạm phát sóng âm nhạc cộng đồng Spytify" } else { "Spytify community music streaming station" }} }
                                    }
                                }
                                input {
                                    class: "plain-input",
                                    placeholder: if vi { "Nhập tên máy chủ..." } else { "Enter server name..." },
                                    value: "{new_server_name()}",
                                    oninput: move |e| new_server_name.set(e.value()),
                                    onkeydown: move |e: KeyboardEvent| {
                                        if e.key() == Key::Enter {
                                            submit_srv();
                                        }
                                    }
                                }
                                div {
                                    style: "display:flex;justify-content:flex-end;gap:8px;",
                                    button {
                                        class: "settings-btn-sec",
                                        onclick: move |_| show_create_server_modal.set(false),
                                        {if vi { "Hủy" } else { "Cancel" }}
                                    }
                                    button {
                                        class: "spyjam-call-btn",
                                        onclick: move |_| submit_srv_btn(),
                                        SvgIcon { path_html: ICON_CHECK, size: 14 }
                                        span { {if vi { "Tạo máy chủ" } else { "Create Server" }} }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // InviteToServerModal
            if show_invite_server_modal() {
                {
                    let target_srv = selected_server_id()
                        .as_deref()
                        .and_then(|sid| spyjam_servers().into_iter().find(|s| s.id == sid));
                    let peers_snapshot = spyjam_profiles();
                    let svc_inv = svc.clone();
                    let my_dname_inv = profile_name();
                    rsx! {
                        div {
                            class: "eq-modal-backdrop",
                            onclick: move |_| show_invite_server_modal.set(false),
                            div {
                                class: "eq-modal modal-card-sm",
                                onclick: move |e| e.stop_propagation(),
                                div {
                                    style: "display:flex;align-items:center;justify-content:space-between;",
                                    div {
                                        style: "display:flex;align-items:center;gap:10px;",
                                        span { style: "color:var(--emerald);display:flex;", SvgIcon { path_html: ICON_USER_PLUS, size: 18 } }
                                        h3 { style: "font-size:15px;font-weight:700;", {if vi { "Mời bạn bè vào máy chủ" } else { "Invite Friends to Server" }} }
                                    }
                                    button {
                                        class: "ghost-icon-btn",
                                        onclick: move |_| show_invite_server_modal.set(false),
                                        SvgIcon { path_html: ICON_CLOSE, size: 15 }
                                    }
                                }
                                if let Some(ref srv) = target_srv {
                                    div { style: "font-size:12px;color:var(--text-muted);",
                                        {if vi { format!("Chọn bạn bè để gửi thiệp mời vào \"{}\":", srv.name) } else { format!("Select a friend to invite to \"{}\":", srv.name) }}
                                    }
                                    div {
                                        style: "max-height:280px;overflow-y:auto;display:flex;flex-direction:column;gap:8px;",
                                        for prof in peers_snapshot.iter().filter(|p| p.id != svc_inv.user_id && !p.id.starts_with("usr_custom_")) {
                                            {
                                                let disp = if prof.display_name.is_empty() { prof.username.clone() } else { prof.display_name.clone() };
                                                let srv_id_i = srv.id.clone();
                                                let srv_name_i = srv.name.clone();
                                                let tid_i = prof.id.clone();
                                                let disp_i = disp.clone();
                                                let s_i = svc_inv.clone();
                                                let dn_i = my_dname_inv.clone();
                                                rsx! {
                                                    div {
                                                        key: "invp_{prof.id}",
                                                        class: "spyjam-friend-card",
                                                        div {
                                                            div { style: "font-size:13px;font-weight:600;", "{disp}" }
                                                            div { style: "font-size:11px;color:var(--text-muted);", "@{prof.username}" }
                                                        }
                                                        button {
                                                            class: "spyjam-join-btn",
                                                            onclick: move |_| {
                                                                let r_id = dm_room_id(&s_i.user_id, &tid_i);
                                                                let inv_obj = CloudServerInvite {
                                                                    id: format!("srv_inv_{srv_id_i}_{tid_i}"),
                                                                    server_id: srv_id_i.clone(),
                                                                    server_name: srv_name_i.clone(),
                                                                    inviter_id: s_i.user_id.clone(),
                                                                    inviter_username: s_i.username.clone(),
                                                                    inviter_display_name: dn_i.clone(),
                                                                    target_user_id: tid_i.clone(),
                                                                    created_at: String::new(),
                                                                };
                                                                let dm_msg = SpyJamDmMessage {
                                                                    id: format!("dm_inv_{}", &Uuid::new_v4().simple().to_string()[..10]),
                                                                    room_id: r_id.clone(),
                                                                    sender_id: s_i.user_id.clone(),
                                                                    receiver_id: tid_i.clone(),
                                                                    sender_username: s_i.username.clone(),
                                                                    sender_display_name: dn_i.clone(),
                                                                    content: format!("📩 Mời bạn tham gia máy chủ \"{srv_name_i}\": spytify://station/join/{srv_id_i}"),
                                                                    image_url: None,
                                                                    created_at: String::new(),
                                                                };
                                                                save_dm_local(&s_i.db, &dm_msg);
                                                                if active_dm_user().as_ref().map(|u| &u.id) == Some(&tid_i) {
                                                                    dm_messages.write().push(dm_msg.clone());
                                                                }
                                                                if let Some(ref rt) = s_i.rt_handle {
                                                                    rt.send_server_invite_update("invite".to_string(), inv_obj.clone());
                                                                    rt.send_dm_notify(r_id, tid_i.clone(), dm_msg.clone());
                                                                }
                                                                let cfg = s_i.cloud_cfg.clone();
                                                                spawn(async move {
                                                                    let _ = push_cloud_server_invite(cfg.clone(), &inv_obj).await;
                                                                    let _ = post_dm_message(cfg, &dm_msg).await;
                                                                });
                                                                status_note.set(format!("Đã gửi lời mời vào \"{srv_name_i}\" tới {disp_i}!"));
                                                                show_invite_server_modal.set(false);
                                                            },
                                                            {if vi { "Mời" } else { "Invite" }}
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
            }

            // CreateChannelModal
            if show_create_channel_modal() {
                {
                    let svc_ch = svc.clone();
                    let mut submit_ch = move || {
                        let cname = new_channel_name().trim().to_string();
                        if cname.is_empty() { return; }
                        let Some(sid) = selected_server_id() else { return; };
                        let kind = new_channel_kind();
                        let ch_id = format!(
                            "ch_{}_{}",
                            if kind == "voice" { "v" } else { "t" },
                            &Uuid::new_v4().simple().to_string()[..8]
                        );
                        let new_ch = SpyJamChannel {
                            id: ch_id.clone(),
                            name: cname,
                            kind: kind.clone(),
                        };
                        let mut updated_srv = None;
                        {
                            let mut srvs = spyjam_servers.write();
                            if let Some(s) = srvs.iter_mut().find(|s| s.id == sid) {
                                s.channels.push(new_ch);
                                updated_srv = Some(s.clone());
                            }
                        }
                        if kind != "voice" {
                            selected_channel_id.set(Some(ch_id));
                            spyjam_messages.set(Vec::new());
                        }
                        new_channel_name.set(String::new());
                        show_create_channel_modal.set(false);
                        if let Some(us) = updated_srv {
                            let c = svc_ch.cloud_cfg.clone();
                            spawn(async move { let _ = update_cloud_server(c, &us).await; });
                        }
                    };
                    let mut submit_ch_btn = submit_ch.clone();
                    rsx! {
                        div {
                            class: "eq-modal-backdrop",
                            onclick: move |_| show_create_channel_modal.set(false),
                            div {
                                class: "eq-modal modal-card-sm",
                                onclick: move |e| e.stop_propagation(),
                                div {
                                    style: "display:flex;align-items:center;justify-content:space-between;",
                                    div {
                                        style: "display:flex;align-items:center;gap:10px;",
                                        span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_HASH, size: 18 } }
                                        h3 { style: "font-size:15px;font-weight:700;", {if vi { "Tạo kênh mới" } else { "Create Channel" }} }
                                    }
                                    button {
                                        class: "ghost-icon-btn",
                                        onclick: move |_| show_create_channel_modal.set(false),
                                        SvgIcon { path_html: ICON_CLOSE, size: 15 }
                                    }
                                }
                                div {
                                    style: "display:grid;grid-template-columns:1fr 1fr;gap:8px;",
                                    button {
                                        class: if new_channel_kind() != "voice" { "eq-preset-chip active" } else { "eq-preset-chip" },
                                        onclick: move |_| new_channel_kind.set("text".to_string()),
                                        {if vi { "# Kênh Chat" } else { "# Text Channel" }}
                                    }
                                    button {
                                        class: if new_channel_kind() == "voice" { "eq-preset-chip active" } else { "eq-preset-chip" },
                                        onclick: move |_| new_channel_kind.set("voice".to_string()),
                                        {if vi { "🔊 Phòng Thoại" } else { "🔊 Voice Room" }}
                                    }
                                }
                                input {
                                    class: "plain-input",
                                    placeholder: if vi { "Nhập tên kênh..." } else { "Enter channel name..." },
                                    value: "{new_channel_name()}",
                                    oninput: move |e| new_channel_name.set(e.value()),
                                    onkeydown: move |e: KeyboardEvent| {
                                        if e.key() == Key::Enter { submit_ch(); }
                                    }
                                }
                                div {
                                    style: "display:flex;justify-content:flex-end;gap:8px;",
                                    button {
                                        class: "settings-btn-sec",
                                        onclick: move |_| show_create_channel_modal.set(false),
                                        {if vi { "Hủy" } else { "Cancel" }}
                                    }
                                    button {
                                        class: "spyjam-call-btn",
                                        onclick: move |_| submit_ch_btn(),
                                        SvgIcon { path_html: ICON_CHECK, size: 14 }
                                        span { {if vi { "Tạo kênh" } else { "Create" }} }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Floating Incoming Voice Call Toast
            if let Some(ref cinv) = incoming_call() {
                {
                    let cinv_acc = cinv.clone();
                    let cinv_dec = cinv.clone();
                    let svc_inc = svc.clone();
                    let svc_dec = svc.clone();
                    let dname_inc = profile_name();
                    let dname_dec = dname_inc.clone();
                    rsx! {
                        div {
                            class: "incoming-call-toast",
                            div {
                                style: "display:flex;align-items:center;gap:12px;",
                                div {
                                    class: "spyjam-avatar-wrap",
                                    style: "width:42px;height:42px;font-size:14px;border:1.5px solid #10b981;",
                                    span { {cinv.from_user_name.chars().next().unwrap_or('S').to_uppercase().to_string()} }
                                }
                                div {
                                    style: "min-width:0;flex:1;",
                                    div { style: "font-size:11px;font-weight:700;color:#10b981;",
                                        {if cinv.is_dm_call {
                                            if vi { "CUỘC GỌI THOẠI ĐẾN" } else { "INCOMING VOICE CALL" }
                                        } else {
                                            if vi { "MỜI VÀO PHÒNG THOẠI" } else { "VOICE ROOM INVITE" }
                                        }}
                                    }
                                    div { style: "font-size:14px;font-weight:700;color:#fff;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;", "{cinv.from_user_name}" }
                                    div { style: "font-size:11px;color:var(--text-muted);", "{cinv.server_name} · {cinv.channel_name}" }
                                }
                            }
                            div {
                                style: "display:flex;gap:8px;justify-content:flex-end;",
                                button {
                                    class: "spyjam-call-btn danger",
                                    onclick: move |_| {
                                        let _ = document::eval("window.__spytifyVoice && window.__spytifyVoice.stopRingtone();");
                                        if let Some(ref rt) = svc_dec.rt_handle {
                                            rt.send_call_declined(
                                                cinv_dec.from_user_id.clone(),
                                                cinv_dec.channel_id.clone(),
                                                cinv_dec.is_dm_call,
                                                dname_dec.clone(),
                                            );
                                        }
                                        incoming_call.set(None);
                                    },
                                    SvgIcon { path_html: ICON_PHONE_OFF, size: 13 }
                                    span { {if vi { "Từ chối" } else { "Decline" }} }
                                }
                                button {
                                    class: "spyjam-join-btn",
                                    onclick: move |_| {
                                        let _ = document::eval("window.__spytifyVoice && window.__spytifyVoice.stopRingtone();");
                                        let lk_room = if cinv_acc.is_dm_call {
                                            format!("spytify_{}", cinv_acc.channel_id)
                                        } else {
                                            format!("spytify_{}_{}", cinv_acc.server_id, cinv_acc.channel_id)
                                        };
                                        active_voice.set(Some((cinv_acc.server_id.clone(), cinv_acc.channel_id.clone(), cinv_acc.from_user_name.clone())));
                                        dm_call_connected.set(cinv_acc.is_dm_call);
                                        outgoing_call_target.set(None);
                                        if let Some(ref rt) = svc_inc.rt_handle {
                                            rt.send_call_accepted(
                                                cinv_acc.from_user_id.clone(),
                                                cinv_acc.channel_id.clone(),
                                                cinv_acc.is_dm_call,
                                            );
                                            if !cinv_acc.is_dm_call {
                                                rt.set_voice_state(cinv_acc.server_id.clone(), cinv_acc.channel_id.clone(), voice_muted());
                                            }
                                        }
                                        if svc_inc.cloud_cfg.is_livekit_ready() {
                                            if let Ok(tok) = create_livekit_token(
                                                &svc_inc.cloud_cfg.livekit_api_key,
                                                &svc_inc.cloud_cfg.livekit_api_secret,
                                                &lk_room,
                                                &svc_inc.user_id,
                                                &dname_inc,
                                                3600,
                                            ) {
                                                join_livekit_voice_js(&svc_inc.cloud_cfg.livekit_url, &tok, &lk_room, !voice_muted() && !voice_deafened());
                                            }
                                        }
                                        nav.write().navigate(AppView::SpyJam);
                                        if cinv_acc.is_dm_call {
                                            spyjam_friends_mode.set(true);
                                            if let Some(p) = spyjam_profiles().into_iter().find(|p| p.id == cinv_acc.from_user_id) {
                                                active_dm_user.set(Some(p));
                                            }
                                        } else {
                                            spyjam_friends_mode.set(false);
                                            selected_server_id.set(Some(cinv_acc.server_id.clone()));
                                        }
                                        incoming_call.set(None);
                                    },
                                    {if vi { "Nghe máy" } else { "Answer" }}
                                }
                            }
                        }
                    }
                }
            }

            // AuthModal (Login / Register + Saved Local Profiles + Cloud Sync)
            if show_auth_modal() {
                {
                    let saved_users = svc
                        .db
                        .as_ref()
                        .and_then(|d| d.get_all_local_users().ok())
                        .unwrap_or_default();
                    let svc_auth = svc.clone();
                    let svc_2fa = svc.clone();
                    let finalize_login = move |user: LocalUser, s_fin: AppServices| {
                        let has_2fa = if let Some(ref db) = s_fin.db {
                            let _ = db.kv_set("ferrum_auth", "active_user_id", &user.id);
                            favorites.set(db.get_favorites(&user.id).unwrap_or_default());
                            favorite_ids.set(favorites().iter().map(|t| t.id.clone()).collect());
                            albums.set(db.kv_get("ferrum_albums", &user.id).ok().flatten().and_then(|j| serde_json::from_str(&j).ok()).unwrap_or_default());
                            db.kv_get("ferrum_totp", &user.id).ok().flatten().filter(|v| !v.trim().is_empty()).is_some()
                        } else {
                            false
                        };
                        totp_enabled.set(has_2fa);
                        totp_setup_secret.set(None);
                        let disp = if user.display_name.trim().is_empty() { user.username.clone() } else { user.display_name.clone() };
                        active_user_id.set(user.id.clone());
                        active_username.set(user.username.clone());
                        active_user_label.set(format!("@{}", user.username));
                        active_email.set(user.email.clone());
                        is_guest_session.set(false);
                        profile_name.set(disp.clone());
                        if let Some(ref rt) = s_fin.rt_handle {
                            rt.update_identity(user.id.clone(), user.username.clone(), disp);
                        }
                        if s_fin.cloud_cfg.is_supabase_ready() {
                            let cfg_pull = s_fin.cloud_cfg.clone();
                            let db_pull = s_fin.db.clone();
                            let uid_pull = user.id.clone();
                            spawn(async move {
                                if let Ok(bundle) = cloud_sync_pull(cfg_pull, &uid_pull).await {
                                    if let Some(dn) = bundle.display_name { profile_name.set(dn); }
                                    if let Some(bi) = bundle.bio { profile_bio.set(bi); }
                                    if let Some(ac) = bundle.accent_color { accent_color.set(ac); }
                                    if let Some(tm) = bundle.theme_mode { theme_mode.set(tm); }
                                    {
                                        let deleted_ids = load_deleted_album_ids(&db_pull, &uid_pull);
                                        let mapped: Vec<FerrumAlbum> = bundle
                                            .albums
                                            .into_iter()
                                            .map(|(id, title, tracks)| FerrumAlbum {
                                                id,
                                                title,
                                                tracks,
                                                cover_art: None,
                                                description: None,
                                            })
                                            .collect();
                                        let merged = merge_cloud_albums_respecting_tombstones(
                                            albums(),
                                            mapped,
                                            &deleted_ids,
                                            |a| a.id.as_str(),
                                        );
                                        persist_albums(&db_pull, &uid_pull, &merged);
                                        albums.set(merged);
                                    }
                                    if !bundle.favorites.is_empty() {
                                        favorite_ids.set(bundle.favorites.iter().map(|t| t.id.clone()).collect());
                                        favorites.set(bundle.favorites);
                                    }
                                }
                            });
                        }
                        auth_password.set(String::new());
                        pending_totp_user.set(None);
                        pending_totp_code.set(String::new());
                        show_auth_modal.set(false);
                        status_note.set(format!("Xin chào @{}!", user.username));
                    };
                    let finalize_login_cb = finalize_login.clone();
                    let finalize_login_2fa = finalize_login.clone();
                    let finalize_login_google = finalize_login.clone();
                    let svc_google = svc_auth.clone();
                    let mut submit_auth = move || {
                        let is_reg = auth_tab() == "register";
                        let ident = auth_identifier();
                        let pass = auth_password();
                        if let Err(err_m) = validate_auth_inputs(&ident, &pass, is_reg) {
                            auth_error.set(err_m);
                            return;
                        }
                        auth_error.set(String::new());
                        auth_success.set(String::new());
                        auth_busy.set(true);

                        let email_in = auth_email_input().trim().to_string();
                        let disp_in = auth_display_input().trim().to_string();
                        let s = svc_auth.clone();
                        let mut fin_cb = finalize_login_cb.clone();

                        spawn(async move {
                            if is_reg {
                                let email_opt = if email_in.is_empty() { None } else { Some(email_in.as_str()) };
                                let local_res = if let Some(ref db) = s.db {
                                    db.register(&ident, email_opt, &pass, &disp_in)
                                } else {
                                    Err("Không thể mở cơ sở dữ liệu cục bộ.".to_string())
                                };
                                match local_res {
                                    Ok(user) => {
                                        if let Some(ref db) = s.db {
                                            if let Some((ph, slt)) = db.get_user_credentials(&user.id) {
                                                let _ = cloud_register(
                                                    s.cloud_cfg.clone(),
                                                    &user.id,
                                                    &user.username,
                                                    user.email.as_deref(),
                                                    if user.display_name.trim().is_empty() { &user.username } else { &user.display_name },
                                                    &ph,
                                                    &slt,
                                                ).await;
                                            }
                                            let _ = db.kv_set("ferrum_auth", "active_user_id", &user.id);
                                        }
                                        totp_enabled.set(false);
                                        totp_setup_secret.set(None);
                                        let disp = if user.display_name.trim().is_empty() { user.username.clone() } else { user.display_name.clone() };
                                        active_user_id.set(user.id.clone());
                                        active_username.set(user.username.clone());
                                        active_user_label.set(format!("@{}", user.username));
                                        active_email.set(user.email);
                                        is_guest_session.set(false);
                                        profile_name.set(disp.clone());
                                        if let Some(ref rt) = s.rt_handle {
                                            rt.update_identity(user.id, user.username, disp);
                                        }
                                        auth_password.set(String::new());
                                        show_auth_modal.set(false);
                                        status_note.set(if vi { "Đăng ký & đăng nhập thành công!" } else { "Account created & signed in!" }.to_string());
                                    }
                                    Err(e) => auth_error.set(e),
                                }
                            } else {
                                let local_try = s.db.as_ref().and_then(|d| d.login(&ident, &pass).ok());
                                let user_resolved = if let Some(u) = local_try {
                                    Ok(u)
                                } else {
                                    match cloud_login(s.cloud_cfg.clone(), &ident, &pass).await {
                                        Ok(cp) => {
                                            if let Some(ref db) = s.db {
                                                db.import_user(
                                                    &cp.id,
                                                    &cp.username,
                                                    cp.email.as_deref(),
                                                    &cp.password_hash,
                                                    &cp.salt,
                                                    &cp.display_name,
                                                    cp.avatar.as_deref(),
                                                    None,
                                                )
                                            } else {
                                                Err("Không có DB cục bộ.".to_string())
                                            }
                                        }
                                        Err(e) => Err(e),
                                    }
                                };

                                match user_resolved {
                                    Ok(user) => {
                                        let has_totp = s
                                            .db
                                            .as_ref()
                                            .and_then(|d| d.kv_get("ferrum_totp", &user.id).ok().flatten())
                                            .filter(|v| !v.trim().is_empty())
                                            .is_some();
                                        if has_totp {
                                            pending_totp_user.set(Some(user));
                                            pending_totp_code.set(String::new());
                                        } else {
                                            fin_cb(user, s);
                                        }
                                    }
                                    Err(e) => auth_error.set(e),
                                }
                            }
                            auth_busy.set(false);
                        });
                    };
                    let mut submit_auth_btn = submit_auth.clone();
                    rsx! {
                        div {
                            class: "eq-modal-backdrop",
                            onclick: move |_| {
                                pending_totp_user.set(None);
                                pending_totp_code.set(String::new());
                                show_auth_modal.set(false);
                            },
                            div {
                                class: "eq-modal modal-card-sm",
                                onclick: move |e| e.stop_propagation(),
                                div {
                                    style: "display:flex;align-items:center;justify-content:space-between;",
                                    div {
                                        style: "display:flex;align-items:center;gap:10px;",
                                        span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_LOCK, size: 18 } }
                                        h3 { style: "font-size:15px;font-weight:700;", {if vi { "Tài khoản Spytify" } else { "Spytify Account" }} }
                                    }
                                    button {
                                        class: "ghost-icon-btn",
                                        onclick: move |_| {
                                            pending_totp_user.set(None);
                                            pending_totp_code.set(String::new());
                                            show_auth_modal.set(false);
                                        },
                                        SvgIcon { path_html: ICON_CLOSE, size: 15 }
                                    }
                                }
                                if let Some(ref pu) = pending_totp_user() {
                                    {
                                        let pu_ok = pu.clone();
                                        let svc_ok = svc_2fa.clone();
                                        let mut fin_ok = finalize_login_2fa.clone();
                                        let pu_enter = pu.clone();
                                        let svc_enter = svc_2fa.clone();
                                        let mut fin_enter = finalize_login_2fa.clone();
                                        rsx! {
                                            div {
                                                style: "display:flex;flex-direction:column;gap:10px;padding:6px 0;",
                                                div { style: "display:flex;align-items:center;gap:8px;color:var(--emerald);font-weight:700;font-size:13px;",
                                                    SvgIcon { path_html: ICON_SHIELD_CHECK, size: 16 }
                                                    span { {if vi { format!("Xác thực 2 bước cho @{}", pu.username) } else { format!("2FA Verification for @{}", pu.username) }} }
                                                }
                                                p { style: "font-size:12px;color:var(--text-muted);line-height:1.45;",
                                                    {if vi { "Nhập mã 6 số từ ứng dụng Google Authenticator của bạn." } else { "Enter the 6-digit code from Google Authenticator." }}
                                                }
                                                input {
                                                    class: "plain-input",
                                                    placeholder: if vi { "Mã 6 số (VD: 123456)..." } else { "6-digit code..." },
                                                    value: "{pending_totp_code()}",
                                                    oninput: move |e| pending_totp_code.set(e.value()),
                                                    onkeydown: move |e: KeyboardEvent| {
                                                        if e.key() == Key::Enter {
                                                            let sec = svc_enter.db.as_ref().and_then(|d| d.kv_get("ferrum_totp", &pu_enter.id).ok().flatten()).unwrap_or_default();
                                                            if verify_totp_code(&sec, &pending_totp_code(), now_millis() / 1000) {
                                                                fin_enter(pu_enter.clone(), svc_enter.clone());
                                                            } else {
                                                                auth_error.set(if vi { "Mã 2FA 6 số không đúng." } else { "Invalid 6-digit 2FA code." }.to_string());
                                                            }
                                                        }
                                                    }
                                                }
                                                if !auth_error().is_empty() {
                                                    div { style: "font-size:12px;color:#fb7185;", "{auth_error()}" }
                                                }
                                                div {
                                                    style: "display:flex;justify-content:flex-end;gap:8px;",
                                                    button {
                                                        class: "settings-btn-sec",
                                                        onclick: move |_| {
                                                            pending_totp_user.set(None);
                                                            pending_totp_code.set(String::new());
                                                            auth_error.set(String::new());
                                                        },
                                                        {if vi { "Quay lại" } else { "Back" }}
                                                    }
                                                    button {
                                                        class: "spyjam-call-btn",
                                                        onclick: move |_| {
                                                            let sec = svc_ok.db.as_ref().and_then(|d| d.kv_get("ferrum_totp", &pu_ok.id).ok().flatten()).unwrap_or_default();
                                                            if verify_totp_code(&sec, &pending_totp_code(), now_millis() / 1000) {
                                                                fin_ok(pu_ok.clone(), svc_ok.clone());
                                                            } else {
                                                                auth_error.set(if vi { "Mã 2FA 6 số không đúng." } else { "Invalid 6-digit 2FA code." }.to_string());
                                                            }
                                                        },
                                                        SvgIcon { path_html: ICON_CHECK, size: 14 }
                                                        span { {if vi { "Xác nhận 2FA" } else { "Verify 2FA" }} }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                } else {
                                    {
                                        let s_g = svc_google.clone();
                                        let fin_g = finalize_login_google.clone();
                                        rsx! {
                                            button {
                                                r#type: "button",
                                                class: "google-oauth-btn",
                                                disabled: auth_busy() || google_auth_busy(),
                                                onclick: move |_| {
                                                    if auth_busy() || google_auth_busy() {
                                                        return;
                                                    }
                                                    auth_error.set(String::new());
                                                    auth_success.set(String::new());
                                                    google_auth_busy.set(true);
                                                    let s = s_g.clone();
                                                    let mut fin_google = fin_g.clone();
                                                    spawn(async move {
                                                        let resolved = match run_google_oauth_login(s.cloud_cfg.clone()).await {
                                                            Ok(gp) => {
                                                                match cloud_login_or_create_google_user(
                                                                    s.cloud_cfg.clone(),
                                                                    &gp.google_id,
                                                                    &gp.email,
                                                                    &gp.display_name,
                                                                    gp.avatar.as_deref(),
                                                                )
                                                                .await
                                                                {
                                                                    Ok(cp) => {
                                                                        if let Some(ref db) = s.db {
                                                                            db.import_user(
                                                                                &cp.id,
                                                                                &cp.username,
                                                                                cp.email.as_deref(),
                                                                                &cp.password_hash,
                                                                                &cp.salt,
                                                                                &cp.display_name,
                                                                                cp.avatar.as_deref(),
                                                                                None,
                                                                            )
                                                                        } else {
                                                                            Err("Không có DB cục bộ.".to_string())
                                                                        }
                                                                    }
                                                                    Err(e) => Err(e),
                                                                }
                                                            }
                                                            Err(e) => Err(e),
                                                        };
                                                        match resolved {
                                                            Ok(user) => {
                                                                let has_totp = s
                                                                    .db
                                                                    .as_ref()
                                                                    .and_then(|d| d.kv_get("ferrum_totp", &user.id).ok().flatten())
                                                                    .filter(|v| !v.trim().is_empty())
                                                                    .is_some();
                                                                if has_totp {
                                                                    pending_totp_user.set(Some(user));
                                                                    pending_totp_code.set(String::new());
                                                                } else {
                                                                    fin_google(user, s);
                                                                }
                                                            }
                                                            Err(e) => auth_error.set(e),
                                                        }
                                                        google_auth_busy.set(false);
                                                    });
                                                },
                                                span {
                                                    style: "display:inline-flex;align-items:center;justify-content:center;flex-shrink:0;",
                                                    dangerous_inner_html: "<svg width=\"18\" height=\"18\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><path fill=\"#4285F4\" d=\"M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.09z\"/><path fill=\"#34A853\" d=\"M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z\"/><path fill=\"#FBBC05\" d=\"M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.07H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.93l2.85-2.22.81-.62z\"/><path fill=\"#EA4335\" d=\"M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.07l3.66 2.84c.87-2.6 3.3-4.53 6.16-4.53z\"/></svg>"
                                                }
                                                if google_auth_busy() {
                                                    if vi { "Đang mở trình duyệt Google..." } else { "Waiting for Google sign-in..." }
                                                } else {
                                                    if vi { "Tiếp tục với Google" } else { "Continue with Google" }
                                                }
                                            }
                                            div {
                                                class: "auth-divider-row",
                                                span { class: "auth-divider-line" }
                                                span { class: "auth-divider-text", {if vi { "hoặc" } else { "or" }} }
                                                span { class: "auth-divider-line" }
                                            }
                                        }
                                    }
                                    div {
                                        class: "auth-tabs",
                                        button {
                                            class: if auth_tab() != "register" { "auth-tab active" } else { "auth-tab" },
                                            onclick: move |_| {
                                                auth_tab.set("login".to_string());
                                                auth_error.set(String::new());
                                            },
                                            {if vi { "Đăng nhập" } else { "Sign In" }}
                                        }
                                        button {
                                            class: if auth_tab() == "register" { "auth-tab active" } else { "auth-tab" },
                                            onclick: move |_| {
                                                auth_tab.set("register".to_string());
                                                auth_error.set(String::new());
                                            },
                                            {if vi { "Đăng ký" } else { "Register" }}
                                        }
                                    }
                                    if !saved_users.is_empty() && auth_tab() != "register" {
                                        div {
                                            style: "display:flex;flex-direction:column;gap:6px;",
                                            span { style: "font-size:11px;color:var(--text-muted);", {if vi { "Tài khoản đã lưu trên máy:" } else { "Saved local accounts:" }} }
                                            div {
                                                class: "auth-saved-list",
                                                for su in saved_users.iter() {
                                                    {
                                                        let uname_pick = su.username.clone();
                                                        let su_id = su.id.clone();
                                                        let su_un = su.username.clone();
                                                        let su_dn = if su.display_name.trim().is_empty() { su.username.clone() } else { su.display_name.clone() };
                                                        let su_em = su.email.clone();
                                                        let svc_quick = svc.clone();
                                                        rsx! {
                                                            button {
                                                                key: "su_{su.id}",
                                                                class: "auth-saved-chip",
                                                                title: if vi { "Bấm để chuyển nhanh tài khoản cục bộ" } else { "Click to quick-switch" },
                                                                onclick: move |_| {
                                                                    let has_2fa = if let Some(ref db) = svc_quick.db {
                                                                        let _ = db.kv_set("ferrum_auth", "active_user_id", &su_id);
                                                                        favorites.set(db.get_favorites(&su_id).unwrap_or_default());
                                                                        favorite_ids.set(favorites().iter().map(|t| t.id.clone()).collect());
                                                                        albums.set(db.kv_get("ferrum_albums", &su_id).ok().flatten().and_then(|j| serde_json::from_str(&j).ok()).unwrap_or_default());
                                                                        db.kv_get("ferrum_totp", &su_id).ok().flatten().filter(|v| !v.trim().is_empty()).is_some()
                                                                    } else {
                                                                        false
                                                                    };
                                                                    totp_enabled.set(has_2fa);
                                                                    totp_setup_secret.set(None);
                                                                    active_user_id.set(su_id.clone());
                                                                    active_username.set(su_un.clone());
                                                                    active_user_label.set(format!("@{uname_pick}"));
                                                                    active_email.set(su_em.clone());
                                                                    is_guest_session.set(false);
                                                                    profile_name.set(su_dn.clone());
                                                                    if let Some(ref rt) = svc_quick.rt_handle {
                                                                        rt.update_identity(su_id.clone(), su_un.clone(), su_dn.clone());
                                                                    }
                                                                    show_auth_modal.set(false);
                                                                    status_note.set(format!("Đã chuyển sang @{uname_pick}"));
                                                                },
                                                                SvgIcon { path_html: ICON_USER, size: 12 }
                                                                span { "@{su.username}" }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    div {
                                        style: "display:flex;flex-direction:column;gap:8px;",
                                        input {
                                            class: "plain-input",
                                            placeholder: if auth_tab() == "register" {
                                                if vi { "Tên tài khoản (@username)..." } else { "Username..." }
                                            } else {
                                                if vi { "Tên tài khoản hoặc Email..." } else { "Username or Email..." }
                                            },
                                            value: "{auth_identifier()}",
                                            oninput: move |e| auth_identifier.set(e.value()),
                                        }
                                        if auth_tab() == "register" {
                                            div {
                                                style: "position:relative;display:flex;align-items:center;",
                                                span { style: "position:absolute;left:10px;color:var(--text-muted);display:flex;pointer-events:none;", SvgIcon { path_html: ICON_MAIL, size: 13 } }
                                                input {
                                                    class: "plain-input",
                                                    style: "padding-left:30px;",
                                                    placeholder: if vi { "Email (tùy chọn để đồng bộ)..." } else { "Email (optional)..." },
                                                    value: "{auth_email_input()}",
                                                    oninput: move |e| auth_email_input.set(e.value()),
                                                }
                                            }
                                            input {
                                                class: "plain-input",
                                                placeholder: if vi { "Tên hiển thị..." } else { "Display Name..." },
                                                value: "{auth_display_input()}",
                                                oninput: move |e| auth_display_input.set(e.value()),
                                            }
                                        }
                                        input {
                                            class: "plain-input",
                                            r#type: "password",
                                            placeholder: if vi { "Mật khẩu..." } else { "Password..." },
                                            value: "{auth_password()}",
                                            oninput: move |e| auth_password.set(e.value()),
                                            onkeydown: move |e: KeyboardEvent| {
                                                if e.key() == Key::Enter { submit_auth(); }
                                            }
                                        }
                                    }
                                    if !auth_error().is_empty() {
                                        div { style: "font-size:12px;color:#fb7185;", "{auth_error()}" }
                                    }
                                    if !auth_success().is_empty() {
                                        div { style: "font-size:12px;color:var(--emerald);", "{auth_success()}" }
                                    }
                                    div {
                                        style: "display:flex;justify-content:flex-end;gap:8px;",
                                        button {
                                            class: "settings-btn-sec",
                                            onclick: move |_| show_auth_modal.set(false),
                                            {if vi { "Đóng" } else { "Cancel" }}
                                        }
                                        button {
                                            class: "spyjam-call-btn",
                                            disabled: auth_busy(),
                                            onclick: move |_| submit_auth_btn(),
                                            SvgIcon { path_html: ICON_CHECK, size: 14 }
                                            span {
                                                {if auth_busy() {
                                                    if vi { "Đang xử lý..." } else { "Working..." }
                                                } else if auth_tab() == "register" {
                                                    if vi { "Tạo tài khoản" } else { "Register" }
                                                } else {
                                                    if vi { "Đăng nhập" } else { "Sign In" }
                                                }}
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // SpytifyRemoteModal (ConnectModal.tsx exact parity)
            if show_remote_modal() {
                {
                    let svc_rem = svc.clone();
                    let svc_rem_push = svc.clone();
                    let is_on = remote_host_enabled();
                    let host_dot_cls = if is_on { "background:#34d399;" } else { "background:#52525b;" };
                    let host_stat_txt = if is_on {
                        if vi { "· Đang bật" } else { "· Active" }
                    } else if vi {
                        "· Đang tắt"
                    } else {
                        "· Off"
                    };
                    let host_stat_col = if is_on { "color:#34d399;" } else { "color:#71717a;" };
                    let main_btn_style = if is_on {
                        "width:100%;padding:10px 14px;border-radius:12px;font-size:12px;font-weight:600;border:1px solid rgba(239,68,68,0.28);background:rgba(239,68,68,0.1);color:#f87171;cursor:pointer;"
                    } else {
                        "width:100%;padding:10px 14px;border-radius:12px;font-size:12px;font-weight:700;border:1px solid #fff;background:#ffffff;color:#09090b;cursor:pointer;"
                    };
                    rsx! {
                        div {
                            class: "eq-modal-backdrop",
                            onclick: move |_| show_remote_modal.set(false),
                            div {
                                class: "eq-modal modal-card-sm",
                                style: "background:#111115;border:1px solid rgba(255,255,255,0.08);gap:14px;",
                                onclick: move |e| e.stop_propagation(),

                                // Header
                                div {
                                    style: "display:flex;align-items:flex-start;justify-content:space-between;padding-bottom:12px;border-bottom:1px solid rgba(255,255,255,0.07);",
                                    div {
                                        h3 { style: "font-size:14px;font-weight:600;color:#fff;", {if vi { "Chế độ Remote" } else { "Spytify Remote" }} }
                                        p { style: "font-size:12px;color:#a1a1aa;margin-top:2px;",
                                            {if vi { "Điều khiển phát nhạc từ xa trên máy tính" } else { "Remote playback control for Desktop" }}
                                        }
                                    }
                                    button {
                                        class: "ghost-icon-btn",
                                        onclick: move |_| show_remote_modal.set(false),
                                        SvgIcon { path_html: ICON_CLOSE, size: 15 }
                                    }
                                }

                                // Current Track Card
                                if let Some(ref tr_now) = cur_track {
                                    div {
                                        style: "padding:10px 12px;border-radius:12px;background:rgba(255,255,255,0.03);border:1px solid rgba(255,255,255,0.07);display:flex;align-items:center;gap:10px;",
                                        div {
                                            style: "width:40px;height:40px;border-radius:8px;overflow:hidden;background:#27272a;border:1px solid rgba(255,255,255,0.08);display:flex;align-items:center;justify-content:center;flex-shrink:0;",
                                            if let Some(ref cov) = tr_now.cover_art {
                                                img { src: "{cov}", style: "width:100%;height:100%;object-fit:cover;" }
                                            } else {
                                                SvgIcon { path_html: ICON_MUSIC, size: 14 }
                                            }
                                        }
                                        div {
                                            style: "flex:1;min-width:0;",
                                            div { class: "track-title", style: "font-size:12px;", "{tr_now.title}" }
                                            div { class: "track-artist", style: "font-size:11px;", "{tr_now.artist}" }
                                        }
                                        span {
                                            style: "font-size:10px;font-weight:600;padding:2px 8px;border-radius:6px;background:rgba(255,255,255,0.05);border:1px solid rgba(255,255,255,0.08);color:#d4d4d8;flex-shrink:0;",
                                            "Desktop"
                                        }
                                    }
                                }

                                // Desktop Host Card
                                div {
                                    style: "padding:12px 14px;border-radius:12px;background:rgba(255,255,255,0.03);border:1px solid rgba(255,255,255,0.07);display:flex;align-items:center;gap:10px;",
                                    span { style: "width:8px;height:8px;border-radius:50%;flex-shrink:0;{host_dot_cls}" }
                                    div {
                                        style: "flex:1;min-width:0;",
                                        div {
                                            style: "display:flex;align-items:center;gap:6px;",
                                            span { style: "font-size:12px;font-weight:600;color:#fff;", "Spytify Desktop" }
                                            span { style: "font-size:11px;font-weight:500;{host_stat_col}", "{host_stat_txt}" }
                                        }
                                        div { style: "font-size:11px;color:#a1a1aa;margin-top:2px;",
                                            {if is_guest_session() {
                                                if vi { "Đăng nhập tài khoản để ghép nối với điện thoại".to_string() } else { "Sign in to pair with your phone".to_string() }
                                            } else if vi {
                                                format!("Tài khoản {} • Cho phép điện thoại điều khiển từ xa", active_user_label())
                                            } else {
                                                format!("Account {} • Allow phone remote control", active_user_label())
                                            }}
                                        }
                                        if !remote_last_cmd().is_empty() {
                                            div { style: "font-size:10px;color:var(--accent);margin-top:3px;font-variant-numeric:tabular-nums;",
                                                "Lệnh gần nhất: {remote_last_cmd()}"
                                            }
                                        }
                                    }
                                }

                                // Primary Action Button (exact ConnectModal style)
                                div {
                                    style: "display:flex;flex-direction:column;gap:8px;",
                                    if is_guest_session() {
                                        button {
                                            style: "{main_btn_style}",
                                            onclick: move |_| {
                                                show_remote_modal.set(false);
                                                auth_error.set(String::new());
                                                auth_success.set(String::new());
                                                show_auth_modal.set(true);
                                            },
                                            {if vi { "Đăng nhập để bật Remote" } else { "Sign In to Enable Remote" }}
                                        }
                                    } else {
                                        button {
                                            style: "{main_btn_style}",
                                            onclick: move |_| {
                                                let next = !remote_host_enabled();
                                                remote_host_enabled.set(next);
                                                if let Some(ref db) = svc_rem.db {
                                                    let _ = db.kv_set("ferrum_prefs", "remote_host_enabled", if next { "true" } else { "false" });
                                                }
                                                if let Some(ref rt) = svc_rem.rt_handle {
                                                    rt.set_remote_host(next, "Spytify Ferrum Desktop".to_string());
                                                    if next {
                                                        rt.broadcast_remote_state(build_remote_state_snapshot());
                                                    }
                                                }
                                            },
                                            {if is_on {
                                                if vi { "Tắt chế độ Remote" } else { "Turn Off Remote" }
                                            } else if vi {
                                                "Bật chế độ Remote"
                                            } else {
                                                "Enable Remote Mode"
                                            }}
                                        }
                                        if is_on {
                                            button {
                                                class: "settings-btn-sec",
                                                style: "width:100%;justify-content:center;",
                                                onclick: move |_| {
                                                    if let Some(ref rt) = svc_rem_push.rt_handle {
                                                        rt.broadcast_remote_state(build_remote_state_snapshot());
                                                        remote_last_cmd.set("STATE PUSHED".to_string());
                                                    }
                                                },
                                                SvgIcon { path_html: ICON_REFRESH, size: 13 }
                                                span { {if vi { "Đồng bộ trạng thái ngay" } else { "Broadcast State Now" }} }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // GitHub Release Update Modal
            if show_update_modal() {
                if let Some(ref info) = update_modal_info() {
                    {
                        let dl_url = info.download_url.clone();
                        let rel_url = info.release_url.clone();
                        rsx! {
                            div {
                                class: "eq-modal-backdrop",
                                onclick: move |_| show_update_modal.set(false),
                                div {
                                    class: "eq-modal modal-card-md",
                                    onclick: move |e| e.stop_propagation(),
                                    div {
                                        style: "display:flex;align-items:center;justify-content:space-between;",
                                        div {
                                            style: "display:flex;align-items:center;gap:10px;",
                                            span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_SPARKLES, size: 18 } }
                                            div {
                                                span { class: "badge-pill badge-crimson", "{info.version}" }
                                                h3 { style: "font-size:16px;font-weight:800;margin-top:4px;", "{info.name}" }
                                            }
                                        }
                                        button {
                                            class: "ghost-icon-btn",
                                            onclick: move |_| show_update_modal.set(false),
                                            SvgIcon { path_html: ICON_CLOSE, size: 15 }
                                        }
                                    }
                                    if !info.published_at.is_empty() {
                                        div {
                                            style: "font-size:11.5px;color:var(--text-muted);margin-top:6px;",
                                            {if vi { format!("Phát hành: {}", info.published_at) } else { format!("Published: {}", info.published_at) }}
                                        }
                                    }
                                    div {
                                        class: "update-notes-box",
                                        style: "margin-top:10px;",
                                        {if info.notes.trim().is_empty() {
                                            if vi { "Bản cập nhật cải thiện hiệu năng và sửa lỗi cho Spytify Ferrum.".to_string() } else { "Performance improvements and bug fixes for Spytify Ferrum.".to_string() }
                                        } else {
                                            info.notes.clone()
                                        }}
                                    }
                                    div {
                                        style: "display:flex;justify-content:flex-end;gap:8px;margin-top:14px;flex-wrap:wrap;",
                                        button {
                                            class: "settings-btn-sec",
                                            onclick: move |_| {
                                                if let Err(e) = open_external_url(&rel_url) {
                                                    status_note.set(e);
                                                }
                                            },
                                            SvgIcon { path_html: ICON_EXTERNAL_LINK, size: 13 }
                                            span { "GitHub" }
                                        }
                                        button {
                                            class: "settings-btn-sec",
                                            onclick: move |_| show_update_modal.set(false),
                                            {if vi { "Để sau" } else { "Later" }}
                                        }
                                        button {
                                            class: "btn-primary-cta",
                                            style: "padding:7px 14px;font-size:12px;",
                                            onclick: move |_| {
                                                match open_external_url(&dl_url) {
                                                    Ok(_) => show_update_modal.set(false),
                                                    Err(e) => status_note.set(e),
                                                }
                                            },
                                            SvgIcon { path_html: ICON_DOWNLOAD, size: 14 }
                                            span { {if vi { "Tải bộ cài" } else { "Download Installer" }} }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ImportAlbumModal (YouTube / Spotify / SoundCloud)
            if show_import_album_modal() {
                {
                    let svc_imp = svc.clone();
                    let detected_prov = detect_external_playlist_provider(&import_album_url());
                    let (proc_n, tot_n, match_n) = import_album_progress();
                    let pct_n = if tot_n > 0 { ((proc_n * 100) / tot_n).min(100) } else { 0 };
                    rsx! {
                        div {
                            class: "eq-modal-backdrop",
                            onclick: move |_| {
                                import_cancel_flag().store(true, std::sync::atomic::Ordering::Relaxed);
                                import_album_busy.set(false);
                                show_import_album_modal.set(false);
                            },
                            div {
                                class: "eq-modal modal-card-md",
                                onclick: move |e| e.stop_propagation(),
                                div {
                                    style: "display:flex;align-items:center;justify-content:space-between;",
                                    div {
                                        style: "display:flex;align-items:center;gap:10px;",
                                        span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_LINK, size: 18 } }
                                        div {
                                            h3 { style: "font-size:16px;font-weight:700;", {if vi { "Nhập Album từ Link" } else { "Import Album from Link" }} }
                                            p { style: "font-size:11.5px;color:var(--text-muted);margin-top:2px;", {if vi { "Hỗ trợ YouTube Playlist, Spotify Playlist/Album & SoundCloud Set" } else { "Supports YouTube Playlists, Spotify Playlists/Albums & SoundCloud Sets" }} }
                                        }
                                    }
                                    button {
                                        class: "ghost-icon-btn",
                                        onclick: move |_| {
                                            import_cancel_flag().store(true, std::sync::atomic::Ordering::Relaxed);
                                            import_album_busy.set(false);
                                            show_import_album_modal.set(false);
                                        },
                                        SvgIcon { path_html: ICON_CLOSE, size: 15 }
                                    }
                                }
                                div {
                                    style: "display:flex;flex-direction:column;gap:10px;margin-top:12px;",
                                    div {
                                        style: "display:flex;align-items:center;justify-content:space-between;gap:8px;",
                                        label { style: "font-size:12px;font-weight:600;color:var(--text-secondary);", {if vi { "Đường link Playlist / Album" } else { "Playlist / Album URL" }} }
                                        if let Some(prov) = detected_prov {
                                            span {
                                                class: "provider-badge",
                                                {match prov {
                                                    "youtube" => "YouTube",
                                                    "spotify" => "Spotify",
                                                    "soundcloud" => "SoundCloud",
                                                    _ => "Link",
                                                }}
                                            }
                                        }
                                    }
                                    input {
                                        class: "plain-input",
                                        placeholder: "https://youtube.com/playlist?list=... | open.spotify.com/... | soundcloud.com/...",
                                        value: "{import_album_url()}",
                                        disabled: import_album_busy(),
                                        oninput: move |e| import_album_url.set(e.value()),
                                    }
                                    input {
                                        class: "plain-input",
                                        placeholder: if vi { "Tên Album tuỳ chọn (để trống để giữ tên gốc)..." } else { "Optional Album Title (leave empty to keep original)..." },
                                        value: "{import_album_custom_title()}",
                                        disabled: import_album_busy(),
                                        oninput: move |e| import_album_custom_title.set(e.value()),
                                    }
                                    if import_album_busy() {
                                        div {
                                            class: "import-progress-box",
                                            div {
                                                style: "display:flex;justify-content:space-between;font-size:11.5px;font-variant-numeric:tabular-nums;",
                                                span { "{import_album_status()}" }
                                                if tot_n > 0 {
                                                    span { style: "color:var(--accent);font-weight:700;", "{proc_n}/{tot_n} ({match_n})" }
                                                }
                                            }
                                            if tot_n > 0 {
                                                div {
                                                    class: "import-progress-track",
                                                    div { class: "import-progress-fill", style: "width:{pct_n}%;" }
                                                }
                                            }
                                        }
                                    }
                                    if !import_album_error().is_empty() {
                                        div {
                                            style: "padding:10px 12px;border-radius:10px;background:rgba(239,68,68,0.12);border:1px solid rgba(239,68,68,0.3);color:#fca5a5;font-size:11.5px;",
                                            "{import_album_error()}"
                                        }
                                    }
                                }
                                div {
                                    style: "display:flex;justify-content:flex-end;gap:8px;margin-top:14px;",
                                    button {
                                        class: "settings-btn-sec",
                                        onclick: move |_| {
                                            import_cancel_flag().store(true, std::sync::atomic::Ordering::Relaxed);
                                            import_album_busy.set(false);
                                            show_import_album_modal.set(false);
                                        },
                                        {if import_album_busy() { if vi { "Huỷ nhập" } else { "Cancel Import" } } else { if vi { "Đóng" } else { "Close" } }}
                                    }
                                    button {
                                        class: "btn-primary-cta",
                                        style: "padding:8px 16px;font-size:12px;",
                                        disabled: import_album_busy() || import_album_url().trim().is_empty(),
                                        onclick: move |_| {
                                            let url = import_album_url().trim().to_string();
                                            let custom_title = import_album_custom_title().trim().to_string();
                                            if url.is_empty() || import_album_busy() {
                                                return;
                                            }
                                            let cancel = import_cancel_flag();
                                            cancel.store(false, std::sync::atomic::Ordering::Relaxed);
                                            import_album_busy.set(true);
                                            import_album_error.set(String::new());
                                            import_album_progress.set((0, 0, 0));
                                            import_album_status.set(if vi { "Đang phân tích danh sách phát...".to_string() } else { "Fetching playlist metadata...".to_string() });
                                            let db_imp = svc_imp.db.clone();
                                            let uid_imp = active_user_id();
                                            spawn(async move {
                                                match import_external_playlist(&url).await {
                                                    Ok(meta) => {
                                                        if cancel.load(std::sync::atomic::Ordering::Relaxed) {
                                                            import_album_busy.set(false);
                                                            return;
                                                        }
                                                        let final_title = if custom_title.is_empty() { meta.title.clone() } else { custom_title };
                                                        let total = meta.tracks.len();
                                                        let mut mapped: Vec<Track> = Vec::new();
                                                        if meta.provider == "youtube" {
                                                            let ts = now_millis();
                                                            for (idx, it) in meta.tracks.iter().enumerate() {
                                                                if let Some(ref vid) = it.video_id {
                                                                    mapped.push(Track {
                                                                        id: format!("yt_{vid}_{ts}_{idx}"),
                                                                        title: it.title.clone(),
                                                                        artist: it.artist.clone(),
                                                                        album: final_title.clone(),
                                                                        duration_secs: it.duration_secs.max(180),
                                                                        path_or_url: vid.clone(),
                                                                        cover_art: it.thumbnail.clone().or_else(|| meta.cover_art.clone()),
                                                                        source: TrackSource::YouTube,
                                                                        file_size_bytes: None,
                                                                    });
                                                                }
                                                            }
                                                        } else if meta.provider == "soundcloud" {
                                                            let ts = now_millis();
                                                            for (idx, it) in meta.tracks.iter().enumerate() {
                                                                if let Some(ref src_u) = it.source_url {
                                                                    mapped.push(Track {
                                                                        id: format!("sc_{ts}_{idx}"),
                                                                        title: it.title.clone(),
                                                                        artist: it.artist.clone(),
                                                                        album: final_title.clone(),
                                                                        duration_secs: it.duration_secs.max(180),
                                                                        path_or_url: src_u.clone(),
                                                                        cover_art: it.thumbnail.clone().or_else(|| meta.cover_art.clone()),
                                                                        source: TrackSource::SoundCloud,
                                                                        file_size_bytes: None,
                                                                    });
                                                                }
                                                            }
                                                        } else {
                                                            import_album_status.set(if vi { "Đang ghép nguồn phát YouTube cho bài hát Spotify...".to_string() } else { "Matching YouTube audio for Spotify tracks...".to_string() });
                                                            import_album_progress.set((0, total, 0));
                                                            let cursor = std::cell::Cell::new(0usize);
                                                            let processed = std::cell::Cell::new(0usize);
                                                            let matched_cnt = std::cell::Cell::new(0usize);
                                                            let slots: std::cell::RefCell<Vec<Option<Track>>> = std::cell::RefCell::new(vec![None; total]);
                                                            let ts = now_millis();
                                                            let workers = (0..total.clamp(1, 4)).map(|_| {
                                                                let meta_ref = &meta;
                                                                let title_ref = &final_title;
                                                                let cancel_ref = &cancel;
                                                                let cursor_ref = &cursor;
                                                                let proc_ref = &processed;
                                                                let match_ref = &matched_cnt;
                                                                let slots_ref = &slots;
                                                                async move {
                                                                    loop {
                                                                        if cancel_ref.load(std::sync::atomic::Ordering::Relaxed) {
                                                                            break;
                                                                        }
                                                                        let idx = cursor_ref.get();
                                                                        if idx >= total {
                                                                            break;
                                                                        }
                                                                        cursor_ref.set(idx + 1);
                                                                        let item = &meta_ref.tracks[idx];
                                                                        let q = format!("{} {}", item.title, item.artist).trim().to_string();
                                                                        if let Ok(hits) = sources::youtube::search_youtube(&q).await {
                                                                            if !cancel_ref.load(std::sync::atomic::Ordering::Relaxed) {
                                                                                if let Some(best) = pick_best_youtube_match(&item.title, &item.artist, item.duration_secs, &hits) {
                                                                                    match_ref.set(match_ref.get() + 1);
                                                                                    slots_ref.borrow_mut()[idx] = Some(Track {
                                                                                        id: format!("yt_{}_{ts}_{idx}", best.url_or_id),
                                                                                        title: item.title.clone(),
                                                                                        artist: item.artist.clone(),
                                                                                        album: title_ref.clone(),
                                                                                        duration_secs: if item.duration_secs > 0 { item.duration_secs } else { best.duration_secs.max(180) },
                                                                                        path_or_url: best.url_or_id,
                                                                                        cover_art: best.thumbnail.or_else(|| item.thumbnail.clone()).or_else(|| meta_ref.cover_art.clone()),
                                                                                        source: TrackSource::YouTube,
                                                                                        file_size_bytes: None,
                                                                                    });
                                                                                }
                                                                            }
                                                                        }
                                                                        proc_ref.set(proc_ref.get() + 1);
                                                                        import_album_progress.set((proc_ref.get(), total, match_ref.get()));
                                                                    }
                                                                }
                                                            });
                                                            futures_util::future::join_all(workers).await;
                                                            if cancel.load(std::sync::atomic::Ordering::Relaxed) {
                                                                import_album_busy.set(false);
                                                                return;
                                                            }
                                                            mapped = slots.into_inner().into_iter().flatten().collect();
                                                        }

                                                        if mapped.is_empty() {
                                                            import_album_error.set(if vi { "Không tìm thấy nguồn phát hợp lệ cho album này.".to_string() } else { "No playable tracks resolved for this playlist.".to_string() });
                                                            import_album_busy.set(false);
                                                            return;
                                                        }
                                                        let new_id = format!("alb_{}", &Uuid::new_v4().simple().to_string()[..8]);
                                                        let cover_final = meta.cover_art.or_else(|| mapped.first().and_then(|t| t.cover_art.clone()));
                                                        let count_len = mapped.len();
                                                        let new_alb = FerrumAlbum {
                                                            id: new_id.clone(),
                                                            title: final_title.clone(),
                                                            tracks: mapped,
                                                            cover_art: cover_final,
                                                            description: if meta.description.trim().is_empty() { None } else { Some(meta.description) },
                                                        };
                                                        {
                                                            let mut w = albums.write();
                                                            w.insert(0, new_alb);
                                                            persist_albums(&db_imp, &uid_imp, &w);
                                                        }
                                                        selected_album_id.set(Some(new_id));
                                                        status_note.set(format!("Đã nhập Album '{final_title}' ({count_len} bài)!"));
                                                        import_album_busy.set(false);
                                                        show_import_album_modal.set(false);
                                                    }
                                                    Err(e) => {
                                                        if !cancel.load(std::sync::atomic::Ordering::Relaxed) {
                                                            import_album_error.set(e);
                                                        }
                                                        import_album_busy.set(false);
                                                    }
                                                }
                                            });
                                        },
                                        SvgIcon { path_html: ICON_LINK, size: 14 }
                                        span { {if import_album_busy() { if vi { "Đang xử lý..." } else { "Importing..." } } else { if vi { "Nhập thành Album" } else { "Import Album" } }} }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Interactive Guided Walkthrough Tour Overlay (OnboardingTour parity)
            if show_tour() {
                {
                    let steps = tour_steps();
                    let cur_idx = tour_step_idx().min(steps.len().saturating_sub(1));
                    let active_step = &steps[cur_idx];
                    let r_opt = tour_rect();
                    let (card_left, card_top) = compute_tour_card_position(r_opt.as_ref(), 372.0, 260.0);
                    let badge_txt = if vi { active_step.badge_vi } else { active_step.badge_en };
                    let title_txt = if vi { active_step.title_vi } else { active_step.title_en };
                    let desc_txt = if vi { active_step.desc_vi } else { active_step.desc_en };
                    let tip_txt = if vi { active_step.tip_vi } else { active_step.tip_en };
                    let is_last = cur_idx + 1 >= steps.len();
                    rsx! {
                        div {
                            class: if r_opt.is_some() { "" } else { "tour-overlay" },
                            style: if r_opt.is_some() { "position:fixed;inset:0;z-index:9500;" } else { "" },
                            if let Some(ref r) = r_opt {
                                div {
                                    class: "tour-spotlight",
                                    style: "top:{r.top - 4.0}px;left:{r.left - 4.0}px;width:{r.width + 8.0}px;height:{r.height + 8.0}px;",
                                }
                            }
                            div {
                                id: "tour-card-{active_step.id}",
                                class: "tour-card",
                                style: "left:{card_left}px;top:{card_top}px;",
                                onclick: move |e| e.stop_propagation(),
                                div {
                                    style: "display:flex;align-items:center;justify-content:space-between;gap:8px;margin-bottom:8px;",
                                    div {
                                        style: "display:flex;align-items:center;gap:8px;min-width:0;",
                                        span { style: "color:var(--accent);display:flex;flex-shrink:0;", SvgIcon { path_html: active_step.icon_svg, size: 16 } }
                                        span { class: "tour-badge", "{cur_idx + 1}/{steps.len()} • {badge_txt}" }
                                    }
                                    div {
                                        style: "display:flex;align-items:center;gap:4px;flex-shrink:0;",
                                        button {
                                            class: "ghost-icon-btn",
                                            style: "width:auto;height:24px;padding:0 8px;font-size:11px;color:var(--text-secondary);",
                                            onclick: {
                                                let mut ct = close_tour.clone();
                                                move |_| ct()
                                            },
                                            {if vi { "Bỏ qua" } else { "Skip" }}
                                        }
                                        button {
                                            class: "ghost-icon-btn",
                                            style: "width:24px;height:24px;",
                                            onclick: {
                                                let mut ct = close_tour.clone();
                                                move |_| ct()
                                            },
                                            SvgIcon { path_html: ICON_CLOSE, size: 13 }
                                        }
                                    }
                                }
                                h3 { style: "font-size:15px;font-weight:700;line-height:1.3;margin-bottom:6px;", "{title_txt}" }
                                p { style: "font-size:12px;line-height:1.55;color:var(--text-secondary);", "{desc_txt}" }
                                if let Some(tip) = tip_txt {
                                    div { class: "tour-tip", "{tip}" }
                                }
                                div {
                                    style: "margin-top:14px;padding-top:12px;border-top:1px solid rgba(255,255,255,0.08);display:flex;align-items:center;justify-content:space-between;gap:10px;",
                                    div {
                                        class: "tour-dots",
                                        for (d_idx, _) in steps.iter().enumerate() {
                                            {
                                                let mut gt = go_to_tour_step.clone();
                                                rsx! {
                                                    button {
                                                        key: "tdot_{d_idx}",
                                                        class: if d_idx == cur_idx { "tour-dot active" } else { "tour-dot" },
                                                        onclick: move |_| gt(d_idx),
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    div {
                                        style: "display:flex;align-items:center;gap:6px;flex-shrink:0;",
                                        if cur_idx > 0 {
                                            button {
                                                class: "settings-btn-sec",
                                                style: "padding:6px 10px;font-size:11.5px;",
                                                onclick: {
                                                    let mut gt = go_to_tour_step.clone();
                                                    move |_| gt(cur_idx.saturating_sub(1))
                                                },
                                                SvgIcon { path_html: ICON_ARROW_LEFT, size: 13 }
                                                span { {if vi { "Trước" } else { "Back" }} }
                                            }
                                        }
                                        button {
                                            class: "btn-primary-cta",
                                            style: "padding:6px 12px;font-size:11.5px;",
                                            onclick: {
                                                let mut gt = go_to_tour_step.clone();
                                                let mut ct = close_tour.clone();
                                                move |_| {
                                                    if is_last {
                                                        ct();
                                                    } else {
                                                        gt(cur_idx + 1);
                                                    }
                                                }
                                            },
                                            span { {if is_last { if vi { "Hoàn tất" } else { "Finish" } } else if cur_idx == 0 { if vi { "Bắt đầu" } else { "Start" } } else { if vi { "Tiếp theo" } else { "Next" } }} }
                                            SvgIcon { path_html: if is_last { ICON_CHECK } else { ICON_ARROW_RIGHT }, size: 13 }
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

fn sidebar_btn(
    view: AppView,
    label: &str,
    icon_svg: &str,
    badge: Option<(String, &'static str)>,
    active: bool,
    collapsed: bool,
    mut on_nav: impl FnMut(AppView) + 'static,
) -> Element {
    let icon_style = if active || view == AppView::Favorites {
        "color:var(--accent);display:flex;"
    } else {
        "color:#777788;display:flex;"
    };
    let mask_url = icon_svg.strip_prefix("mask:");
    rsx! {
        button {
            class: if active { "nav-item active" } else { "nav-item" },
            title: "{label}",
            onclick: move |_| on_nav(view),
            div {
                class: "nav-item-left",
                span {
                    style: "{icon_style}",
                    if let Some(m_url) = mask_url {
                        span {
                            class: "spyjam-nav-mask",
                            style: "-webkit-mask-image:url('{m_url}');mask-image:url('{m_url}');",
                        }
                    } else {
                        svg {
                            xmlns: "http://www.w3.org/2000/svg",
                            width: "15",
                            height: "15",
                            view_box: "0 0 24 24",
                            fill: "none",
                            stroke: "currentColor",
                            stroke_width: "2",
                            stroke_linecap: "round",
                            stroke_linejoin: "round",
                            dangerous_inner_html: "{icon_svg}",
                        }
                    }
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
            "data-tour": "tracktable-toolbar",
            input {
                class: "plain-input",
                style: "max-width:260px;height:32px;",
                placeholder: if vi { "Lọc nhanh theo tên bài hoặc nghệ sĩ..." } else { "Filter by title or artist..." },
                value: "{table_filter()}",
                oninput: move |e| table_filter.set(e.value()),
            }
            div {
                style: "display:flex;align-items:center;gap:8px;",
                span { style: "font-size:11px;color:var(--text-muted);font-variant-numeric:tabular-nums;", "{total_count} bài" }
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
    downloading_id: Option<&str>,
    downloaded_ids: &HashSet<String>,
    on_play: impl FnMut(Track) + Clone + 'static,
    on_fav: impl FnMut(Track) + Clone + 'static,
    on_album: impl FnMut(Track) + Clone + 'static,
    on_download: impl FnMut(Track) + Clone + 'static,
) -> Element {
    let list_vec = tracks.to_vec();
    let tbl_class = if compact { "track-table compact" } else { "track-table" };
    rsx! {
        div {
            class: "{tbl_class}",
            "data-tour": "tracktable-list",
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
                    let is_dl = downloaded_ids.contains(&tr.id);
                    let is_dl_busy = downloading_id == Some(tr.id.as_str());
                    let show_dl = tr.source != TrackSource::Local;
                    let list_click = list_vec.clone();
                    let tr_fav = tr.clone();
                    let tr_alb = tr.clone();
                    let tr_dl = tr.clone();
                    let mut play_fn = on_play.clone();
                    let mut fav_fn = on_fav.clone();
                    let mut alb_fn = on_album.clone();
                    let mut dl_fn = on_download.clone();
                    let dl_btn_class = if is_dl {
                        "ghost-icon-btn dl-active-btn"
                    } else if is_dl_busy {
                        "ghost-icon-btn active"
                    } else {
                        "ghost-icon-btn"
                    };
                    let dl_btn_title = if is_dl {
                        if vi { "Đã tải offline" } else { "Saved Offline" }
                    } else if vi {
                        "Tải về máy"
                    } else {
                        "Download Offline"
                    };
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
                                if show_dl {
                                    button {
                                        class: "{dl_btn_class}",
                                        style: "width:26px;height:26px;",
                                        title: "{dl_btn_title}",
                                        disabled: is_dl_busy,
                                        onclick: move |e| {
                                            e.stop_propagation();
                                            dl_fn(tr_dl.clone());
                                        },
                                        SvgIcon { path_html: if is_dl { ICON_CHECK_CIRCLE } else { ICON_DOWNLOAD }, size: 13 }
                                    }
                                }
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

#[allow(clippy::too_many_arguments)]
fn send_spyjam_msg(
    svc: &AppServices,
    server_opt: Option<String>,
    channel_opt: Option<String>,
    mut draft: Signal<String>,
    mut pending_img: Signal<Option<String>>,
    mut messages: Signal<Vec<SpyJamMessage>>,
    mut notice: Signal<String>,
    mut queue: Signal<QueueNavigator>,
    mut is_playing: Signal<bool>,
    on_bot_play: &mut (impl FnMut(Track) + Clone + 'static),
) {
    let text_body = draft().trim().to_string();
    let img_opt = pending_img();
    let (Some(srv_id), Some(ch_id)) = (server_opt, channel_opt) else {
        return;
    };
    if text_body.is_empty() && img_opt.is_none() {
        return;
    }
    draft.set(String::new());
    pending_img.set(None);

    let bot_query = text_body
        .strip_prefix("/play ")
        .or_else(|| text_body.strip_prefix("/p "))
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
        content: text_body.clone(),
        image_url: img_opt,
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

    let mut push_bot_reply = |note: String| {
        let bot_msg = SpyJamMessage {
            id: format!("bot_{}", &Uuid::new_v4().simple().to_string()[..10]),
            server_id: srv_id.clone(),
            channel_id: ch_id.clone(),
            sender_id: "usr_music_bot".to_string(),
            sender_username: "ferrum_bot".to_string(),
            sender_display_name: "Ferrum Music Bot".to_string(),
            content: note,
            image_url: None,
            created_at: String::new(),
        };
        messages.write().push(bot_msg.clone());
        if let Some(ref rt) = svc.rt_handle {
            rt.send_chat_broadcast(bot_msg);
        }
    };

    let lower = text_body.to_ascii_lowercase();
    if lower == "/skip" || lower == "/sk" {
        if let Some(next_tr) = queue.write().next_track() {
            let note = format!("⏭️ Đã chuyển sang: {} — {}", next_tr.title, next_tr.artist);
            notice.set(note.clone());
            push_bot_reply(note);
            (on_bot_play.clone())(next_tr);
        } else {
            let note = "📭 Hàng đợi hiện đang trống.".to_string();
            notice.set(note.clone());
            push_bot_reply(note);
        }
        return;
    }
    if lower == "/stop" || lower == "/st" {
        let _ = svc.audio.stop();
        let _ = document::eval("window.__spytifyPlayer && window.__spytifyPlayer.stop();");
        is_playing.set(false);
        queue.write().clear();
        let note = "⏹️ Đã dừng phát nhạc và dọn sạch hàng đợi.".to_string();
        notice.set(note.clone());
        push_bot_reply(note);
        return;
    }
    if lower == "/pause" {
        let _ = svc.audio.pause();
        let _ = document::eval("window.__spytifyPlayer && window.__spytifyPlayer.pause();");
        is_playing.set(false);
        let note = "⏸️ Đã tạm dừng phát nhạc.".to_string();
        notice.set(note.clone());
        push_bot_reply(note);
        return;
    }
    if lower == "/resume" {
        let _ = svc.audio.resume();
        let _ = document::eval("window.__spytifyPlayer && window.__spytifyPlayer.resume();");
        is_playing.set(true);
        let note = "▶️ Tiếp tục phát nhạc.".to_string();
        notice.set(note.clone());
        push_bot_reply(note);
        return;
    }
    if lower == "/loop" || lower == "/l" {
        let next_mode = if queue().repeat_mode == RepeatMode::One {
            RepeatMode::Off
        } else {
            RepeatMode::One
        };
        queue.write().repeat_mode = next_mode;
        let note = if next_mode == RepeatMode::One {
            "🔂 Đã BẬT lặp lại 1 bài (Repeat-One).".to_string()
        } else {
            "➡️ Đã TẮT lặp lại 1 bài.".to_string()
        };
        notice.set(note.clone());
        push_bot_reply(note);
        return;
    }
    if lower == "/queue" || lower == "/q" {
        let q = queue();
        if q.tracks.is_empty() {
            push_bot_reply("📭 Hàng đợi hiện đang trống.".to_string());
        } else {
            let mut lines = vec![format!("📑 Hàng đợi ({} bài):", q.tracks.len())];
            for (i, tr) in q.tracks.iter().take(8).enumerate() {
                let marker = if q.current_index == Some(i) { "▶️ " } else { "" };
                lines.push(format!("{}. {}{} — {}", i + 1, marker, tr.title, tr.artist));
            }
            push_bot_reply(lines.join("\n"));
        }
        return;
    }
    if lower == "/help" {
        let mut lines = vec!["🤖 Danh sách lệnh Music Bot:".to_string()];
        for cmd in BOT_SLASH_COMMANDS {
            lines.push(format!("• {} — {}", cmd.syntax, cmd.description));
        }
        push_bot_reply(lines.join("\n"));
        return;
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
                        image_url: None,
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
