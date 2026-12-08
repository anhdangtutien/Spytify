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
use media_bridge::{default_featured_tracks, GENRE_CATEGORIES, PLAYER_JS};
use media_cache::{decode_data_url_image, format_bytes, DiskMediaCache, MediaKind};
use models::{SearchResult, Track, TrackSource};
use player_state::{
    format_duration, search_result_to_track, source_badge_label, AppView, NavHistory,
    QueueNavigator, RepeatMode, SearchSourceFilter, WindowMode,
};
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

fn init_services() -> (AppServices, Option<Vec<u8>>) {
    let audio = AudioPlayerManager::new();
    let disk_cache = DiskMediaCache::default_location().ok().map(Arc::new);
    let db = DatabaseManager::new().ok().map(Arc::new);

    let (user_id, username, display_name, user_label, raw_avatar, favorites, history, plays) =
        if let Some(ref db_arc) = db {
            let users = db_arc.get_all_local_users().unwrap_or_default();
            let (uid, uname, dname, lbl, av) = users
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
            (uid, uname, dname, lbl, av, favs, hist_tracks, plays)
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
            )
        };

    // Convert any Base64 user avatar into binary disk cache synchronously once at boot.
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

    let mut favorites = use_signal(|| svc.initial_favorites.clone());
    let mut favorite_ids = use_signal(|| {
        svc.initial_favorites
            .iter()
            .map(|t| t.id.clone())
            .collect::<HashSet<String>>()
    });
    let mut history_tracks = use_signal(|| svc.initial_history.clone());
    let mut stats_plays = use_signal(|| svc.initial_plays);

    let mut trending_tracks = use_signal(default_featured_tracks);
    let mut active_genre = use_signal(|| "all".to_string());
    let mut hero_index = use_signal(|| 0usize);
    let mut is_loading_trending = use_signal(|| true);

    let mut search_query = use_signal(String::new);
    let mut search_filter = use_signal(|| SearchSourceFilter::All);
    let mut search_results = use_signal(Vec::<Track>::new);
    let mut is_searching = use_signal(|| false);

    let mut youtube_tracks = use_signal(default_featured_tracks);
    let mut soundcloud_tracks = use_signal(Vec::<Track>::new);
    let mut is_discovering = use_signal(|| false);

    let mut current_track = use_signal(|| Option::<Track>::None);
    let mut is_playing = use_signal(|| false);
    let mut current_time = use_signal(|| 0.0f64);
    let mut duration = use_signal(|| 0.0f64);
    let mut volume = use_signal(|| 0.8f32);
    let mut is_muted = use_signal(|| false);
    let mut vol_before_mute = use_signal(|| 0.8f32);
    let mut status_note = use_signal(|| "Sẵn sàng phát YouTube / Audius 320K / SoundCloud".to_string());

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

    // Spy Jam Realtime state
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

    // Startup async fetches (Audius Trending + Cloud Servers)
    let svc_boot = svc.clone();
    use_effect(move || {
        let svc_t = svc_boot.clone();
        spawn(async move {
            if let Ok(items) = sources::audius::get_trending_audius(12).await {
                let tracks: Vec<Track> = items.into_iter().map(search_result_to_track).collect();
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

    // Shared closure-like starter using helper function via signals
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
        let title_note = format!("Đang phát: {} — {}", track.title, track.artist);
        status_note.set(title_note);
        current_time.set(0.0);
        duration.set(track.duration_secs as f64);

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

    // 250ms Polling Loop: Sync Playback (WebView2 + Rodio) & Drain SpyJam Realtime Events
    let svc_poll = svc.clone();
    let play_for_auto = play_track_now.clone();
    use_future(move || {
        let svc_tick = svc_poll.clone();
        let mut play_auto = play_for_auto.clone();
        async move {
            loop {
                tokio::time::sleep(Duration::from_millis(250)).await;

                // Drain Supabase Realtime events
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

                // Poll active playback state
                let cur_opt = current_track();
                if let Some(tr) = cur_opt {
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

    let handle_search_submit = move || {
        let q = search_query().trim().to_string();
        if q.is_empty() {
            return;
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
            let mut merged: Vec<SearchResult> = Vec::new();
            if let Ok(items) = yt {
                merged.extend(items.into_iter().take(12));
            }
            if let Ok(items) = aud {
                merged.extend(items.into_iter().take(8));
            }
            if let Ok(items) = sc {
                merged.extend(items.into_iter().take(8));
            }
            let tracks: Vec<Track> = merged.into_iter().map(search_result_to_track).collect();
            status_note.set(format!("Tìm thấy {} bài hát", tracks.len()));
            search_results.set(tracks);
            is_searching.set(false);
        });
    };

    let mut navigate_view = move |target: AppView| {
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
            _ => {}
        }
    };

    let win_mode_switch = win.clone();
    let switch_window_mode = move |mode: WindowMode| {
        window_mode.set(mode);
        match mode {
            WindowMode::Mini => {
                always_on_top.set(true);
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

    // ─── Mini Player View ──────────────────────────────────────────
    if window_mode() == WindowMode::Mini {
        let cur = current_track();
        let dur_val = duration().max(1.0);
        let cur_val = current_time().clamp(0.0, dur_val);
        let win_mini_drag = win.clone();
        let win_pin = win.clone();
        let mut sw_full = switch_window_mode.clone();

        return rsx! {
            div {
                class: "mini-shell",
                div {
                    class: "mini-top",
                    onmousedown: move |_| win_mini_drag.drag(),
                    div {
                        style: "display:flex;align-items:center;gap:6px;",
                        button {
                            class: if always_on_top() { "ghost-icon-btn active" } else { "ghost-icon-btn" },
                            style: "width:22px;height:22px;",
                            title: "Always on Top",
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
                            title: "Mở rộng giao diện chính",
                            onclick: move |_| sw_full(WindowMode::Full),
                            SvgIcon { path_html: ICON_MAXIMIZE, size: 12 }
                        }
                        button {
                            class: "ghost-icon-btn",
                            style: "width:24px;height:24px;",
                            title: "Đóng",
                            onclick: handle_close.clone(),
                            SvgIcon { path_html: ICON_CLOSE, size: 13 }
                        }
                    }
                }
                div {
                    class: "mini-mid",
                    div {
                        class: "track-cover",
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
                            SvgIcon {
                                path_html: if is_playing() { ICON_PAUSE } else { ICON_PLAY },
                                size: 14
                            }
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
                    input {
                        r#type: "range",
                        class: "spytify-range",
                        min: "0",
                        max: "{dur_val}",
                        value: "{cur_val}",
                        oninput: handle_seek.clone(),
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

    // ─── Full Spytify Desktop App Shell ────────────────────────────
    let cur_view = nav().current();
    let cur_track = current_track();
    let cur_dur = duration().max(1.0);
    let cur_pos = current_time().clamp(0.0, cur_dur);
    let vol_pct = (volume() * 100.0).round();

    let win_title_drag = win.clone();
    let win_min = win.clone();
    let win_max = win.clone();
    let mut sw_mini_tb = switch_window_mode.clone();
    let mut sw_mini_pb = switch_window_mode.clone();
    let mut nav_title = navigate_view.clone();
    let mut search_submit_tb = handle_search_submit.clone();

    let heroes = trending_tracks();
    let active_hero = heroes
        .get(hero_index() % heroes.len().max(1))
        .cloned();

    let filtered_search: Vec<Track> = search_results()
        .into_iter()
        .filter(|t| match search_filter() {
            SearchSourceFilter::All => true,
            SearchSourceFilter::YouTube => t.source == TrackSource::YouTube,
            SearchSourceFilter::Audius => t.source == TrackSource::Audius,
            SearchSourceFilter::SoundCloud => t.source == TrackSource::SoundCloud,
        })
        .collect();

    rsx! {
        div {
            class: "app-shell",

            // ── CustomTitleBar ──────────────────────────────────────
            header {
                class: "titlebar",
                div {
                    class: "titlebar-left",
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
                }
                div {
                    class: "titlebar-center",
                    button {
                        class: if cur_view == AppView::Home { "home-pill-btn active" } else { "home-pill-btn" },
                        title: "Trang chủ",
                        onclick: move |_| nav_title(AppView::Home),
                        SvgIcon { path_html: ICON_HOME, size: 15 }
                    }
                    div {
                        class: "search-box-wrap",
                        SvgIcon { path_html: ICON_SEARCH, size: 14 }
                        input {
                            class: "search-pill-input",
                            placeholder: "Tìm bài hát, nghệ sĩ, URL YouTube / Audius / SoundCloud...",
                            value: "{search_query()}",
                            oninput: move |e| search_query.set(e.value()),
                            onkeydown: move |e| {
                                if e.key() == Key::Enter {
                                    search_submit_tb();
                                }
                            }
                        }
                    }
                    div {
                        class: "titlebar-drag",
                        onmousedown: move |_| win_title_drag.drag(),
                    }
                }
                div {
                    class: "titlebar-right",
                    div {
                        class: "user-pill",
                        if svc.has_avatar {
                            img { class: "user-avatar-img", src: "{avatar_url}" }
                        } else {
                            span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_USER, size: 14 } }
                        }
                        span { "{svc.user_label}" }
                    }
                    button {
                        class: "ghost-icon-btn",
                        title: "Thu gọn thành Mini Player",
                        onclick: move |_| sw_mini_tb(WindowMode::Mini),
                        SvgIcon { path_html: ICON_MINI, size: 15 }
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

            // ── Main Workspace (Sidebar + Content) ──────────────────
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
                                        span { class: "pulse-dot" }
                                    }
                                    div { class: "brand-sub", "SPY MUSIC" }
                                }
                            }
                        }
                        button {
                            class: "ghost-icon-btn",
                            title: "Thu gọn / Mở rộng Sidebar",
                            onclick: move |_| sidebar_collapsed.set(!sidebar_collapsed()),
                            SvgIcon {
                                path_html: if sidebar_collapsed() { ICON_PANEL_OPEN } else { ICON_PANEL_CLOSE },
                                size: 15
                            }
                        }
                    }

                    div {
                        class: "nav-section",
                        {sidebar_btn(AppView::Home, "Trang chủ & Smart DJ", ICON_AUDIO_LINES, None, cur_view == AppView::Home, sidebar_collapsed(), navigate_view.clone())}
                        {sidebar_btn(AppView::Search, "Tìm kiếm", ICON_SEARCH, None, cur_view == AppView::Search, sidebar_collapsed(), navigate_view.clone())}
                        {sidebar_btn(
                            AppView::SpyJam,
                            "Spy Jam",
                            ICON_RADIO,
                            if !online_peers().is_empty() {
                                Some((format!("{}", online_peers().len()), "badge-pill badge-emerald"))
                            } else if rt_connected() {
                                Some(("LIVE".to_string(), "badge-pill badge-emerald"))
                            } else {
                                None
                            },
                            cur_view == AppView::SpyJam,
                            sidebar_collapsed(),
                            navigate_view.clone(),
                        )}
                        {sidebar_btn(
                            AppView::Queue,
                            "Hàng đợi phát",
                            ICON_QUEUE,
                            Some((format!("{}", queue().tracks.len()), "badge-pill")),
                            cur_view == AppView::Queue,
                            sidebar_collapsed(),
                            navigate_view.clone(),
                        )}
                    }

                    if !sidebar_collapsed() {
                        div { class: "nav-group-label", "THƯ VIỆN" }
                    }

                    div {
                        class: "sidebar-scroll",
                        {sidebar_btn(AppView::YouTube, "YouTube", ICON_YOUTUBE, Some(("YT".to_string(), "badge-pill badge-yt")), cur_view == AppView::YouTube, sidebar_collapsed(), navigate_view.clone())}
                        {sidebar_btn(AppView::SoundCloud, "SoundCloud", ICON_SOUNDCLOUD, Some(("SC".to_string(), "badge-pill badge-sc")), cur_view == AppView::SoundCloud, sidebar_collapsed(), navigate_view.clone())}
                        {sidebar_btn(AppView::Audius, "Audius (320k)", ICON_AUDIUS, Some(("320K".to_string(), "badge-pill badge-aud")), cur_view == AppView::Audius, sidebar_collapsed(), navigate_view.clone())}
                        {sidebar_btn(AppView::Favorites, "Yêu thích", ICON_HEART, Some((format!("{}", favorites().len()), "badge-pill badge-crimson")), cur_view == AppView::Favorites, sidebar_collapsed(), navigate_view.clone())}
                        {sidebar_btn(AppView::History, "Lịch sử nghe", ICON_HISTORY, Some((format!("{}", history_tracks().len()), "badge-pill")), cur_view == AppView::History, sidebar_collapsed(), navigate_view.clone())}
                    }

                    div {
                        class: "sidebar-footer",
                        if sidebar_collapsed() {
                            span { "v0.2" }
                        } else {
                            span { "Spytify Ferrum" }
                            span { class: "badge-pill", "Dioxus" }
                        }
                    }
                }

                main {
                    class: if cur_view == AppView::SpyJam { "main-content spyjam-shell" } else { "main-content" },

                    match cur_view {
                        AppView::Home => {
                            let recent_cards: Vec<Track> = history_tracks()
                                .into_iter()
                                .chain(favorites())
                                .take(8)
                                .collect();
                            let trending_list = trending_tracks();
                            let stats_snap = disk_cache_stats();
                            let svc_clear = svc.clone();

                            rsx! {
                                // Hero Artist Showcase
                                if let Some(hero_tr) = active_hero {
                                    div {
                                        class: "hero-showcase",
                                        div {
                                            class: "hero-left",
                                            div { class: "hero-kicker", "FEATURED ARTIST • MIX" }
                                            h1 { class: "hero-title", "{hero_tr.artist}" }
                                            p {
                                                class: "hero-sub",
                                                "Đang nổi bật: {hero_tr.title} • {stats_plays()} lượt phát • {favorites().len()} yêu thích"
                                            }
                                            div {
                                                class: "hero-actions",
                                                button {
                                                    class: "btn-primary-cta",
                                                    onclick: {
                                                        let mut p = play_track_now.clone();
                                                        let mix = trending_list.clone();
                                                        move |_| {
                                                            if let Some(tr) = queue.write().set_queue_and_play(mix.clone(), hero_index() % mix.len().max(1)) {
                                                                p(tr);
                                                            }
                                                        }
                                                    },
                                                    SvgIcon { path_html: ICON_PLAY, size: 15 }
                                                    span { "Phát Album Mix" }
                                                }
                                                button {
                                                    class: "btn-secondary-pill",
                                                    onclick: move |_| {
                                                        is_loading_trending.set(true);
                                                        spawn(async move {
                                                            if let Ok(items) = sources::audius::get_trending_audius(12).await {
                                                                trending_tracks.set(items.into_iter().map(search_result_to_track).collect());
                                                            }
                                                            is_loading_trending.set(false);
                                                        });
                                                    },
                                                    SvgIcon { path_html: ICON_REFRESH, size: 13 }
                                                    span { "Làm mới" }
                                                }
                                            }
                                        }
                                        div {
                                            class: "hero-right",
                                            div {
                                                class: "hero-art-box",
                                                onclick: {
                                                    let mut p = play_track_now.clone();
                                                    let tr_c = hero_tr.clone();
                                                    move |_| p(tr_c.clone())
                                                },
                                                if let Some(ref cov) = hero_tr.cover_art {
                                                    img { src: "{cov}" }
                                                }
                                            }
                                            div {
                                                class: "hero-dots",
                                                for i in 0..heroes.len().min(8) {
                                                    button {
                                                        key: "{i}",
                                                        class: if i == (hero_index() % heroes.len().max(1)) { "hero-dot active" } else { "hero-dot" },
                                                        onclick: move |_| hero_index.set(i),
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Binary Media Disk Cache Bar
                                div {
                                    class: "cache-strip",
                                    div {
                                        class: "cache-strip-left",
                                        span { style: "color:var(--emerald);display:flex;", SvgIcon { path_html: ICON_HARD_DRIVE, size: 14 } }
                                        span {
                                            "Cache nhị phân AppData: {stats_snap.file_count} ảnh ({stats_snap.cover_count} bìa, {stats_snap.avatar_count} avatar) • {format_bytes(stats_snap.total_bytes)} / 64 MB"
                                        }
                                    }
                                    button {
                                        class: "btn-secondary-pill",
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
                                        SvgIcon { path_html: ICON_TRASH, size: 12 }
                                        span { "Dọn cache" }
                                    }
                                }

                                // Recent / Favorites shelf
                                if !recent_cards.is_empty() {
                                    div {
                                        class: "section-header",
                                        div {
                                            class: "section-title-group",
                                            span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_HISTORY, size: 15 } }
                                            span { "Nghe gần đây & Yêu thích" }
                                        }
                                        span { class: "badge-pill", "{svc.user_label}" }
                                    }
                                    div {
                                        class: "card-shelf",
                                        for (idx, tr) in recent_cards.iter().enumerate() {
                                            {render_square_card(tr, idx, recent_cards.clone(), &cur_track, queue, play_track_now.clone())}
                                        }
                                    }
                                }

                                // Top 10 Trending & Genre Chips
                                div {
                                    class: "section-header",
                                    div {
                                        class: "section-title-group",
                                        span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_TRENDING, size: 16 } }
                                        span { "Bảng Xếp Hạng Thịnh Hành" }
                                        span { class: "badge-pill", "TOP 10" }
                                    }
                                    span { style: "font-size:11px;color:var(--text-muted);", "{status_note()}" }
                                }
                                div {
                                    class: "chip-row",
                                    for (gid, glabel, gquery) in GENRE_CATEGORIES {
                                        button {
                                            key: "{gid}",
                                            class: if active_genre() == *gid { "btn-secondary-pill active" } else { "btn-secondary-pill" },
                                            onclick: move |_| {
                                                active_genre.set((*gid).to_string());
                                                is_loading_trending.set(true);
                                                let q = (*gquery).to_string();
                                                let id = (*gid).to_string();
                                                spawn(async move {
                                                    let res = if id == "all" {
                                                        sources::audius::get_trending_audius(12).await
                                                    } else {
                                                        sources::youtube::search_youtube(&q).await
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
                                            "{glabel}"
                                        }
                                    }
                                }
                                if is_loading_trending() {
                                    p { style: "color:var(--text-muted);padding:12px;", "Đang tải danh sách nhạc..." }
                                } else {
                                    {render_track_table(&trending_list, &cur_track, &favorite_ids(), queue, play_track_now.clone(), toggle_favorite.clone())}
                                }
                            }
                        }

                        AppView::Search => {
                            rsx! {
                                h2 { style: "font-size:20px;font-weight:700;margin-bottom:4px;", "Tìm kiếm đa nguồn" }
                                p { style: "color:var(--text-muted);font-size:12px;margin-bottom:14px;", "{status_note()}" }
                                div {
                                    class: "chip-row",
                                    button {
                                        class: if search_filter() == SearchSourceFilter::All { "btn-secondary-pill active" } else { "btn-secondary-pill" },
                                        onclick: move |_| search_filter.set(SearchSourceFilter::All),
                                        "Tất cả"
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
                                }
                                if is_searching() {
                                    p { style: "color:var(--text-muted);padding:12px;", "Đang tìm kiếm trên YouTube, Audius & SoundCloud..." }
                                } else if filtered_search.is_empty() {
                                    p { style: "color:var(--text-muted);padding:12px;", "Nhập tên bài hát, nghệ sĩ hoặc dán link lên thanh tìm kiếm rồi nhấn Enter." }
                                } else {
                                    {render_track_table(&filtered_search, &cur_track, &favorite_ids(), queue, play_track_now.clone(), toggle_favorite.clone())}
                                }
                            }
                        }

                        AppView::YouTube => {
                            let list = youtube_tracks();
                            rsx! {
                                h2 { style: "font-size:20px;font-weight:700;margin-bottom:4px;", "YouTube Music" }
                                p { style: "color:var(--text-muted);font-size:12px;margin-bottom:14px;", "Phát ổn định qua YouTube IFrame Player API" }
                                div {
                                    class: "chip-row",
                                    for mood in ["V-Pop Remix", "Lofi Chill", "Acoustic", "EDM Workout"] {
                                        button {
                                            key: "{mood}",
                                            class: "btn-secondary-pill",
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
                                            "{mood}"
                                        }
                                    }
                                }
                                {render_track_table(&list, &cur_track, &favorite_ids(), queue, play_track_now.clone(), toggle_favorite.clone())}
                            }
                        }

                        AppView::SoundCloud => {
                            let list = soundcloud_tracks();
                            rsx! {
                                h2 { style: "font-size:20px;font-weight:700;margin-bottom:4px;", "SoundCloud" }
                                p { style: "color:var(--text-muted);font-size:12px;margin-bottom:14px;", "Phát trực tiếp qua SoundCloud Widget API" }
                                div {
                                    class: "chip-row",
                                    for mood in ["Lofi Chill Vietnam", "Deep House", "Indie Vietnam", "Trap Remix"] {
                                        button {
                                            key: "{mood}",
                                            class: "btn-secondary-pill",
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
                                            "{mood}"
                                        }
                                    }
                                }
                                if list.is_empty() {
                                    p { style: "color:var(--text-muted);padding:12px;", "Đang tải gợi ý SoundCloud..." }
                                } else {
                                    {render_track_table(&list, &cur_track, &favorite_ids(), queue, play_track_now.clone(), toggle_favorite.clone())}
                                }
                            }
                        }

                        AppView::Audius => {
                            let list = trending_tracks();
                            rsx! {
                                h2 { style: "font-size:20px;font-weight:700;margin-bottom:4px;", "Audius Studio (320K)" }
                                p { style: "color:var(--text-muted);font-size:12px;margin-bottom:14px;", "Streaming MP3 320kbps tức thì, không quảng cáo" }
                                {render_track_table(&list, &cur_track, &favorite_ids(), queue, play_track_now.clone(), toggle_favorite.clone())}
                            }
                        }

                        AppView::Favorites => {
                            let list = favorites();
                            rsx! {
                                div {
                                    class: "section-header",
                                    style: "margin-top:0;",
                                    h2 { style: "font-size:20px;font-weight:700;", "Bài hát yêu thích ({list.len()})" }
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
                                        span { "Phát tất cả" }
                                    }
                                }
                                if list.is_empty() {
                                    p { style: "color:var(--text-muted);padding:12px;", "Chưa có bài hát yêu thích trong SQLite." }
                                } else {
                                    {render_track_table(&list, &cur_track, &favorite_ids(), queue, play_track_now.clone(), toggle_favorite.clone())}
                                }
                            }
                        }

                        AppView::History => {
                            let list = history_tracks();
                            rsx! {
                                div {
                                    class: "section-header",
                                    style: "margin-top:0;",
                                    h2 { style: "font-size:20px;font-weight:700;", "Lịch sử nghe gần đây ({list.len()})" }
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
                                        span { "Phát tất cả" }
                                    }
                                }
                                {render_track_table(&list, &cur_track, &favorite_ids(), queue, play_track_now.clone(), toggle_favorite.clone())}
                            }
                        }

                        AppView::Queue => {
                            let list = queue().tracks.clone();
                            rsx! {
                                h2 { style: "font-size:20px;font-weight:700;margin-bottom:14px;", "Hàng đợi phát ({list.len()})" }
                                {render_track_table(&list, &cur_track, &favorite_ids(), queue, play_track_now.clone(), toggle_favorite.clone())}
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

                            rsx! {
                                div {
                                    class: "spyjam-layout",

                                    // Left Server & Channel Rail
                                    div {
                                        class: "spyjam-rail-left",
                                        div {
                                            style: "display:flex;align-items:center;justify-content:space-between;",
                                            span { class: "nav-group-label", style: "padding:0;", "MÁY CHỦ" }
                                            button {
                                                class: "ghost-icon-btn",
                                                style: "width:24px;height:24px;",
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
                                                SvgIcon { path_html: ICON_REFRESH, size: 12 }
                                            }
                                        }
                                        div {
                                            style: "display:flex;gap:6px;",
                                            input {
                                                class: "search-pill-input",
                                                style: "padding:0 10px;height:28px;",
                                                placeholder: "Tạo server...",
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
                                                SvgIcon { path_html: ICON_PLUS, size: 14 }
                                            }
                                        }
                                        div {
                                            style: "flex:1;overflow-y:auto;display:flex;flex-direction:column;gap:4px;",
                                            for srv in srvs.iter() {
                                                button {
                                                    key: "{srv.id}",
                                                    class: if active_srv.as_ref().map(|a| &a.id) == Some(&srv.id) { "nav-item active" } else { "nav-item" },
                                                    onclick: {
                                                        let sid = srv.id.clone();
                                                        let cid = srv.channels.iter().find(|c| c.kind != "voice").or_else(|| srv.channels.first()).map(|c| c.id.clone());
                                                        let s = svc_srv.clone();
                                                        move |_| {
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
                                                        }
                                                    },
                                                    span { class: "nav-item-label", "{srv.name}" }
                                                }
                                            }
                                            if let Some(ref srv) = active_srv {
                                                div { class: "nav-group-label", style: "padding:10px 4px 2px;", "KÊNH CHAT" }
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
                                                div { class: "nav-group-label", style: "padding:10px 4px 2px;", "PHÒNG THOẠI (LIVEKIT)" }
                                                for ch in srv.channels.iter().filter(|c| c.kind == "voice") {
                                                    button {
                                                        key: "{ch.id}",
                                                        class: if active_voice().as_ref().map(|v| &v.1) == Some(&ch.id) { "nav-item active" } else { "nav-item" },
                                                        onclick: {
                                                            let sid = srv.id.clone();
                                                            let cid = ch.id.clone();
                                                            let cname = ch.name.clone();
                                                            let s = svc_voice.clone();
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
                                                                    &s.display_name,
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
                                    }

                                    // Center Chat + /play Bot Stream
                                    div {
                                        class: "spyjam-center",
                                        div {
                                            class: "spyjam-chat-header",
                                            div {
                                                style: "display:flex;align-items:center;gap:8px;font-weight:700;",
                                                span { style: "color:var(--accent);display:flex;", SvgIcon { path_html: ICON_HASH, size: 16 } }
                                                span { {active_ch.as_ref().map(|c| c.name.clone()).unwrap_or_else(|| "general".to_string())} }
                                            }
                                            span {
                                                class: if rt_connected() { "badge-pill badge-emerald" } else { "badge-pill badge-sc" },
                                                "{rt_status()}"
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
                                                                span {
                                                                    style: "{sender_style}",
                                                                    "{sender_name}"
                                                                }
                                                                span {
                                                                    style: "font-size:10px;color:var(--text-muted);",
                                                                    "@{m.sender_username}"
                                                                }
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
                                                class: "search-pill-input",
                                                style: "padding-left:14px;",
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
                                                class: "circle-play-btn",
                                                onclick: move |_| {
                                                    send_spyjam_msg(&svc_chat, selected_server_id(), selected_channel_id(), spyjam_draft, spyjam_messages, spyjam_notice, &mut play_bot_cb);
                                                },
                                                SvgIcon { path_html: ICON_SEND, size: 14 }
                                            }
                                        }
                                    }

                                    // Right LiveKit Voice & Online Peers Rail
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
                                                        span { {if voice_muted() { "Bật Mic" } else { "Tắt Mic" }} }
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
                                                style: "border-radius:10px;padding:10px;flex-direction:column;align-items:flex-start;gap:4px;",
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
            }

            // ── Bottom PlayerBar ────────────────────────────────────
            footer {
                class: "playerbar",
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
                            style: "display:flex;align-items:center;gap:6px;margin-top:2px;",
                            span {
                                class: "track-artist",
                                {cur_track.as_ref().map(|t| t.artist.clone()).unwrap_or_else(|| "Spytify Ferrum • Dioxus".to_string())}
                            }
                            if let Some(ref tr) = cur_track {
                                span { class: "{source_badge_class(&tr.source)}", "{source_badge_label(&tr.source)}" }
                            }
                        }
                    }
                    if let Some(ref tr) = cur_track {
                        {
                            let is_fav = favorite_ids().contains(&tr.id);
                            let mut fav_fn = toggle_favorite.clone();
                            let tr_c = tr.clone();
                            rsx! {
                                button {
                                    class: if is_fav { "ghost-icon-btn active" } else { "ghost-icon-btn" },
                                    onclick: move |_| fav_fn(tr_c.clone()),
                                    SvgIcon { path_html: if is_fav { ICON_HEART_FILLED } else { ICON_HEART }, size: 15 }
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
                            class: if queue().is_shuffle { "ghost-icon-btn active" } else { "ghost-icon-btn" },
                            title: "Trộn bài",
                            onclick: move |_| {
                                let mut q = queue.write();
                                q.is_shuffle = !q.is_shuffle;
                            },
                            SvgIcon { path_html: ICON_SHUFFLE, size: 15 }
                        }
                        button {
                            class: "ghost-icon-btn",
                            title: "Bài trước",
                            onclick: handle_prev,
                            SvgIcon { path_html: ICON_SKIP_BACK, size: 16 }
                        }
                        button {
                            class: "circle-play-btn",
                            onclick: handle_toggle_play,
                            SvgIcon { path_html: if is_playing() { ICON_PAUSE } else { ICON_PLAY }, size: 16 }
                        }
                        button {
                            class: "ghost-icon-btn",
                            title: "Bài tiếp",
                            onclick: handle_next,
                            SvgIcon { path_html: ICON_SKIP_FORWARD, size: 16 }
                        }
                        button {
                            class: if queue().repeat_mode != RepeatMode::Off { "ghost-icon-btn active" } else { "ghost-icon-btn" },
                            title: "Lặp lại",
                            onclick: move |_| {
                                let mut q = queue.write();
                                q.repeat_mode = q.repeat_mode.cycle();
                            },
                            SvgIcon { path_html: ICON_REPEAT, size: 15 }
                        }
                    }
                    div {
                        class: "seek-row",
                        span { class: "time-label", "{format_duration(cur_pos)}" }
                        input {
                            r#type: "range",
                            class: "spytify-range",
                            min: "0",
                            max: "{cur_dur}",
                            value: "{cur_pos}",
                            oninput: handle_seek,
                        }
                        span { class: "time-label", style: "text-align:right;", "{format_duration(duration())}" }
                    }
                }

                div {
                    class: "player-right",
                    button {
                        class: if cur_view == AppView::Queue { "ghost-icon-btn active" } else { "ghost-icon-btn" },
                        title: "Hàng đợi phát",
                        onclick: move |_| navigate_view(AppView::Queue),
                        SvgIcon { path_html: ICON_QUEUE, size: 15 }
                    }
                    button {
                        class: "ghost-icon-btn",
                        title: "Mini Player",
                        onclick: move |_| sw_mini_pb(WindowMode::Mini),
                        SvgIcon { path_html: ICON_MINI, size: 15 }
                    }
                    button {
                        class: "ghost-icon-btn",
                        title: "Tắt / Mở tiếng",
                        onclick: handle_mute,
                        SvgIcon { path_html: if is_muted() { ICON_VOLUME_X } else { ICON_VOLUME }, size: 15 }
                    }
                    input {
                        r#type: "range",
                        class: "spytify-range",
                        style: "max-width:96px;",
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

fn render_square_card(
    tr: &Track,
    idx: usize,
    list: Vec<Track>,
    cur_track: &Option<Track>,
    mut queue: Signal<QueueNavigator>,
    mut on_play: impl FnMut(Track) + 'static,
) -> Element {
    let is_active = cur_track.as_ref().map(|c| c.id == tr.id).unwrap_or(false);
    rsx! {
        button {
            key: "{tr.id}",
            class: if is_active { "square-card active" } else { "square-card" },
            onclick: move |_| {
                if let Some(picked) = queue.write().set_queue_and_play(list.clone(), idx) {
                    on_play(picked);
                }
            },
            div {
                class: "square-card-img-wrap",
                if let Some(ref cov) = tr.cover_art {
                    img { src: "{cov}" }
                } else {
                    span { style: "color:var(--text-muted);", SvgIcon { path_html: ICON_MUSIC, size: 28 } }
                }
                div {
                    class: "card-play-fab",
                    SvgIcon { path_html: ICON_PLAY, size: 15 }
                }
            }
            div { class: "card-title", "{tr.title}" }
            div { class: "card-sub", "{tr.artist}" }
        }
    }
}

fn render_track_table(
    tracks: &[Track],
    cur_track: &Option<Track>,
    fav_ids: &HashSet<String>,
    mut queue: Signal<QueueNavigator>,
    on_play: impl FnMut(Track) + Clone + 'static,
    on_fav: impl FnMut(Track) + Clone + 'static,
) -> Element {
    let list_vec = tracks.to_vec();
    rsx! {
        div {
            class: "track-table",
            for (idx, tr) in tracks.iter().take(60).enumerate() {
                {
                    let is_active = cur_track.as_ref().map(|c| c.id == tr.id).unwrap_or(false);
                    let is_fav = fav_ids.contains(&tr.id);
                    let list_click = list_vec.clone();
                    let tr_fav = tr.clone();
                    let mut play_fn = on_play.clone();
                    let mut fav_fn = on_fav.clone();
                    rsx! {
                        div {
                            key: "{tr.id}_{idx}",
                            class: if is_active { "track-row active" } else { "track-row" },
                            button {
                                class: "track-row-main",
                                onclick: move |_| {
                                    if let Some(picked) = queue.write().set_queue_and_play(list_click.clone(), idx) {
                                        play_fn(picked);
                                    }
                                },
                                span { class: "track-idx", "{idx + 1}" }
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
                                    div { class: "track-artist", "{tr.artist}" }
                                }
                                span { class: "{source_badge_class(&tr.source)}", "{source_badge_label(&tr.source)}" }
                            }
                            button {
                                class: if is_fav { "ghost-icon-btn active" } else { "ghost-icon-btn" },
                                onclick: move |_| fav_fn(tr_fav.clone()),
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
