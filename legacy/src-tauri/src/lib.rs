pub mod ai;
pub mod audio;
pub mod db;
pub mod discord_rpc;
pub mod downloader;
pub mod models;
pub mod oauth;
pub mod proxy;
pub mod rust_ui;
pub mod scanner;
pub mod sources;

use ai::MusicAiEngine;
use audio::AudioPlayerManager;
use db::DatabaseManager;
use rust_ui::{RustUiEngine, RustUiSnapshot};
use models::{
    ArtistMix, HistoryItem, PlaybackStatus, RecommendationResult, SearchResult, Track, TrainingReport, User,
    UserStats,
};
use tauri::{
    menu::{Menu, MenuItem},
    tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent},
    Emitter, Manager, State, WindowEvent,
};
use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, AtomicU8, Ordering};
use std::sync::Mutex;

static RELATED_CACHE: Mutex<Option<HashMap<String, Vec<SearchResult>>>> = Mutex::new(None);
static CLOSE_TO_TRAY: AtomicBool = AtomicBool::new(true);
static IS_EXITING: AtomicBool = AtomicBool::new(false);
// Performance tier: 0 = low, 1 = medium (default), 2 = high.
// Only the low tier enables Windows EcoQoS / WebView low-memory mode.
static PERFORMANCE_MODE_LEVEL: AtomicU8 = AtomicU8::new(1);

struct PendingDeepLinkState(Mutex<Option<String>>);

fn extract_deep_link_arg<I, S>(args: I) -> Option<String>
where
    I: IntoIterator<Item = S>,
    S: AsRef<str>,
{
    for arg in args {
        let trimmed = arg.as_ref().trim().trim_matches('"');
        if trimmed.len() > 1024 || !trimmed.to_ascii_lowercase().starts_with("spytify://") {
            continue;
        }
        if trimmed.chars().any(|c| c.is_control() || c == ' ' || c == '\n' || c == '\r' || c == '\t') {
            continue;
        }
        // Only the listen-together routes are accepted; anything else is
        // dropped before it can reach the frontend.
        let without_scheme = &trimmed["spytify://".len()..];
        let route_end = without_scheme
            .find(|c| c == '?' || c == '#')
            .unwrap_or(without_scheme.len());
        let route = without_scheme[..route_end].trim_matches('/' ).to_ascii_lowercase();
        if !route.is_empty() && route != "listen" && route != "open" {
            continue;
        }
        return Some(trimmed.to_string());
    }
    None
}

#[cfg(target_os = "windows")]
fn register_spytify_url_protocol() {
    #[link(name = "advapi32")]
    extern "system" {
        fn RegCreateKeyExW(
            h_key: isize,
            lp_sub_key: *const u16,
            reserved: u32,
            lp_class: *const u16,
            dw_options: u32,
            sam_desired: u32,
            lp_security_attributes: *const std::ffi::c_void,
            phk_result: *mut isize,
            lpdw_disposition: *mut u32,
        ) -> i32;
        fn RegSetValueExW(
            h_key: isize,
            lp_value_name: *const u16,
            reserved: u32,
            dw_type: u32,
            lp_data: *const u8,
            cb_data: u32,
        ) -> i32;
        fn RegCloseKey(h_key: isize) -> i32;
    }

    const HKEY_CURRENT_USER: isize = 0x80000001u32 as isize;
    const KEY_WRITE: u32 = 0x20006;
    const REG_SZ: u32 = 1;

    fn to_wide(s: &str) -> Vec<u16> {
        s.encode_utf16().chain(std::iter::once(0)).collect()
    }

    fn set_sz_value(sub_key: &str, value_name: Option<&str>, data: &str) {
        let wide_sub = to_wide(sub_key);
        let wide_name = value_name.map(to_wide);
        let wide_data = to_wide(data);
        let mut hkey: isize = 0;
        let mut disp: u32 = 0;
        unsafe {
            let status = RegCreateKeyExW(
                HKEY_CURRENT_USER,
                wide_sub.as_ptr(),
                0,
                std::ptr::null(),
                0,
                KEY_WRITE,
                std::ptr::null(),
                &mut hkey,
                &mut disp,
            );
            if status == 0 && hkey != 0 {
                let name_ptr = wide_name
                    .as_ref()
                    .map(|v| v.as_ptr())
                    .unwrap_or(std::ptr::null());
                let byte_len = (wide_data.len() * std::mem::size_of::<u16>()) as u32;
                let _ = RegSetValueExW(
                    hkey,
                    name_ptr,
                    0,
                    REG_SZ,
                    wide_data.as_ptr() as *const u8,
                    byte_len,
                );
                let _ = RegCloseKey(hkey);
            }
        }
    }

    let Ok(exe_path) = std::env::current_exe() else {
        return;
    };
    let exe_str = exe_path.to_string_lossy();
    let command_val = format!("\"{}\" \"%1\"", exe_str);
    let icon_val = format!("\"{}\",0", exe_str);

    set_sz_value(r"Software\Classes\spytify", None, "URL:Spytify Protocol");
    set_sz_value(r"Software\Classes\spytify", Some("URL Protocol"), "");
    set_sz_value(r"Software\Classes\spytify\DefaultIcon", None, &icon_val);
    set_sz_value(
        r"Software\Classes\spytify\shell\open\command",
        None,
        &command_val,
    );
}

#[cfg(not(target_os = "windows"))]
fn register_spytify_url_protocol() {}

#[tauri::command]
fn consume_pending_deep_link(state: State<'_, PendingDeepLinkState>) -> Option<String> {
    state.0.lock().ok().and_then(|mut g| g.take())
}

#[tauri::command]
fn open_mini_player_window(app: tauri::AppHandle) -> Result<(), String> {
    if let Some(mini) = app.get_webview_window("mini") {
        let _ = mini.show();
        let _ = mini.unminimize();
        let _ = mini.set_always_on_top(true);
        let _ = mini.set_focus();
        return Ok(());
    }

    let _ = tauri::WebviewWindowBuilder::new(
        &app,
        "mini",
        tauri::WebviewUrl::default()
    )
    .title("Spytify Mini Player")
    .inner_size(500.0, 130.0)
    .min_inner_size(480.0, 120.0)
    .decorations(false)
    .background_color(tauri::window::Color(6, 6, 8, 255))
    .always_on_top(true)
    .resizable(true)
    .shadow(true)
    .initialization_script("window.__IS_MINI_PLAYER__ = true; window.location.hash = '#mini';")
    .build()
    .map_err(|e| e.to_string())?;

    Ok(())
}

#[tauri::command]
fn close_mini_player_window(app: tauri::AppHandle) -> Result<(), String> {
    if let Some(mini) = app.get_webview_window("mini") {
        let _ = mini.hide();
    }
    Ok(())
}

#[tauri::command]
fn set_mini_player_mode(app: tauri::AppHandle, enabled: bool) -> Result<(), String> {
    if enabled {
        open_mini_player_window(app)
    } else {
        close_mini_player_window(app)
    }
}

#[tauri::command]
fn set_close_to_tray(enabled: bool) {
    CLOSE_TO_TRAY.store(enabled, Ordering::SeqCst);
}

#[tauri::command]
fn get_close_to_tray() -> bool {
    CLOSE_TO_TRAY.load(Ordering::SeqCst)
}

#[tauri::command]
fn set_tray_tooltip(app: tauri::AppHandle, tooltip: String) {
    if let Some(tray) = app.tray_by_id("main-tray") {
        let _ = tray.set_tooltip(Some(tooltip));
    }
}

#[tauri::command]
async fn discord_rpc_update(
    client_id: String,
    details: String,
    state: String,
    large_text: String,
    large_image: Option<String>,
    is_playing: bool,
    elapsed_secs: Option<u64>,
    remaining_secs: Option<u64>,
    buttons: Option<Vec<discord_rpc::DiscordRpcButton>>,
) -> Result<String, String> {
    tokio::task::spawn_blocking(move || {
        discord_rpc::update_presence_blocking(
            client_id,
            details,
            state,
            large_text,
            large_image,
            is_playing,
            elapsed_secs,
            remaining_secs,
            buttons,
        )
    })
    .await
    .map_err(|e| format!("Discord RPC task failed: {}", e))?
}

#[tauri::command]
async fn discord_rpc_clear() -> Result<(), String> {
    let _ = tokio::task::spawn_blocking(|| {
        discord_rpc::clear_presence_blocking();
    })
    .await;
    Ok(())
}

#[tauri::command]
fn exit_app(app: tauri::AppHandle) {
    if !IS_EXITING.swap(true, Ordering::SeqCst) {
        let app_handle = app.clone();
        tauri::async_runtime::spawn(async move {
            tokio::time::sleep(tokio::time::Duration::from_millis(200)).await;
            app_handle.exit(0);
        });
    }
}

#[cfg(target_os = "windows")]
mod win_mem {
    #[repr(C)]
    pub struct ProcessEntry32W {
        pub dw_size: u32,
        pub cnt_usage: u32,
        pub th32_process_id: u32,
        pub th32_default_heap_id: usize,
        pub th32_module_id: u32,
        pub cnt_threads: u32,
        pub th32_parent_process_id: u32,
        pub pc_pri_class_base: i32,
        pub dw_flags: u32,
        pub sz_exe_file: [u16; 260],
    }

    #[repr(C)]
    pub struct ProcessMemoryCounters {
        pub cb: u32,
        pub page_fault_count: u32,
        pub peak_working_set_size: usize,
        pub working_set_size: usize,
        pub quota_peak_paged_pool_usage: usize,
        pub quota_paged_pool_usage: usize,
        pub quota_peak_non_paged_pool_usage: usize,
        pub quota_non_paged_pool_usage: usize,
        pub pagefile_usage: usize,
        pub peak_pagefile_usage: usize,
    }

    #[repr(C)]
    pub struct ProcessPowerThrottlingState {
        pub version: u32,
        pub control_mask: u32,
        pub state_mask: u32,
    }

    #[link(name = "kernel32")]
    extern "system" {
        pub fn GetCurrentProcess() -> isize;
        pub fn GetCurrentProcessId() -> u32;
        pub fn OpenProcess(desired_access: u32, inherit_handle: i32, process_id: u32) -> isize;
        pub fn CloseHandle(object: isize) -> i32;
        pub fn K32EmptyWorkingSet(process: isize) -> i32;
        pub fn K32GetProcessMemoryInfo(process: isize, counters: *mut ProcessMemoryCounters, cb: u32) -> i32;
        pub fn CreateToolhelp32Snapshot(flags: u32, process_id: u32) -> isize;
        pub fn Process32FirstW(snapshot: isize, lppe: *mut ProcessEntry32W) -> i32;
        pub fn Process32NextW(snapshot: isize, lppe: *mut ProcessEntry32W) -> i32;
        pub fn SetProcessInformation(
            h_process: isize,
            process_information_class: u32,
            process_information: *const std::ffi::c_void,
            process_information_size: u32,
        ) -> i32;
        pub fn SetPriorityClass(h_process: isize, dw_priority_class: u32) -> i32;
    }
}

#[cfg(target_os = "windows")]
fn get_tree_pids(root_pid: u32) -> std::collections::HashSet<u32> {
    use win_mem::*;
    let mut tree_pids = std::collections::HashSet::new();
    tree_pids.insert(root_pid);

    unsafe {
        let snapshot = CreateToolhelp32Snapshot(0x00000002, 0); // TH32CS_SNAPPROCESS
        if snapshot != -1 && snapshot != 0 {
            let mut entries: Vec<(u32, u32)> = Vec::new();
            let mut entry: ProcessEntry32W = std::mem::zeroed();
            entry.dw_size = std::mem::size_of::<ProcessEntry32W>() as u32;

            if Process32FirstW(snapshot, &mut entry) != 0 {
                loop {
                    entries.push((entry.th32_process_id, entry.th32_parent_process_id));
                    if Process32NextW(snapshot, &mut entry) == 0 {
                        break;
                    }
                }
            }
            CloseHandle(snapshot);

            let mut added = true;
            while added {
                added = false;
                for &(pid, ppid) in &entries {
                    if tree_pids.contains(&ppid) && !tree_pids.contains(&pid) {
                        tree_pids.insert(pid);
                        added = true;
                    }
                }
            }
        }
    }
    tree_pids
}

#[cfg(target_os = "windows")]
pub fn get_tree_working_set() -> usize {
    use win_mem::*;
    let mut total_bytes = 0usize;
    unsafe {
        let root_pid = GetCurrentProcessId();
        let tree_pids = get_tree_pids(root_pid);

        for pid in tree_pids {
            let h_proc = if pid == root_pid {
                GetCurrentProcess()
            } else {
                OpenProcess(0x0400 | 0x1000, 0, pid) // PROCESS_QUERY_INFORMATION | PROCESS_QUERY_LIMITED_INFORMATION
            };
            if h_proc != 0 {
                let mut counters: ProcessMemoryCounters = std::mem::zeroed();
                counters.cb = std::mem::size_of::<ProcessMemoryCounters>() as u32;
                if K32GetProcessMemoryInfo(h_proc, &mut counters, counters.cb) != 0 {
                    total_bytes += counters.working_set_size;
                }
                if pid != root_pid {
                    CloseHandle(h_proc);
                }
            }
        }
    }
    total_bytes
}

#[cfg(target_os = "windows")]
pub fn trim_single_process_tree() {
    use win_mem::*;
    unsafe {
        let root_pid = GetCurrentProcessId();
        let tree_pids = get_tree_pids(root_pid);

        for pid in tree_pids {
            let h_proc = if pid == root_pid {
                GetCurrentProcess()
            } else {
                OpenProcess(0x0400 | 0x0100, 0, pid) // PROCESS_QUERY_INFORMATION | PROCESS_SET_QUOTA
            };
            if h_proc != 0 {
                K32EmptyWorkingSet(h_proc);
                if pid != root_pid {
                    CloseHandle(h_proc);
                }
            }
        }
    }
}

#[cfg(target_os = "windows")]
pub fn trim_process_memory() {
    trim_single_process_tree();
    std::thread::spawn(|| {
        std::thread::sleep(std::time::Duration::from_millis(450));
        trim_single_process_tree();
    });
}

#[cfg(not(target_os = "windows"))]
pub fn trim_process_memory() {}

#[tauri::command]
fn trim_memory() -> Result<(), String> {
    trim_process_memory();
    Ok(())
}

#[cfg(target_os = "windows")]
pub fn set_process_tree_efficiency_mode(enabled: bool) {
    use win_mem::*;
    const PROCESS_SET_INFORMATION: u32 = 0x0200;
    const PROCESS_QUERY_LIMITED_INFORMATION: u32 = 0x1000;
    const PROCESS_POWER_THROTTLING: u32 = 4;
    const PROCESS_POWER_THROTTLING_EXECUTION_SPEED: u32 = 0x1;
    const NORMAL_PRIORITY_CLASS: u32 = 0x0000_0020;
    const IDLE_PRIORITY_CLASS: u32 = 0x0000_0040;

    let throttling = ProcessPowerThrottlingState {
        version: 1,
        control_mask: PROCESS_POWER_THROTTLING_EXECUTION_SPEED,
        state_mask: if enabled {
            PROCESS_POWER_THROTTLING_EXECUTION_SPEED
        } else {
            0
        },
    };
    let priority = if enabled {
        IDLE_PRIORITY_CLASS
    } else {
        NORMAL_PRIORITY_CLASS
    };

    unsafe {
        let root_pid = GetCurrentProcessId();
        let tree_pids = get_tree_pids(root_pid);
        for pid in tree_pids {
            let h_proc = if pid == root_pid {
                GetCurrentProcess()
            } else {
                OpenProcess(
                    PROCESS_SET_INFORMATION | PROCESS_QUERY_LIMITED_INFORMATION,
                    0,
                    pid,
                )
            };
            if h_proc != 0 {
                let _ = SetProcessInformation(
                    h_proc,
                    PROCESS_POWER_THROTTLING,
                    (&throttling as *const ProcessPowerThrottlingState).cast(),
                    std::mem::size_of::<ProcessPowerThrottlingState>() as u32,
                );
                let _ = SetPriorityClass(h_proc, priority);
                if pid != root_pid {
                    CloseHandle(h_proc);
                }
            }
        }
    }
}

#[cfg(not(target_os = "windows"))]
pub fn set_process_tree_efficiency_mode(_enabled: bool) {}

#[cfg(target_os = "windows")]
pub fn set_webview_memory_usage_low(app: &tauri::AppHandle, low: bool) {
    use webview2_com::Microsoft::Web::WebView2::Win32::{
        ICoreWebView2_19, COREWEBVIEW2_MEMORY_USAGE_TARGET_LEVEL_LOW,
        COREWEBVIEW2_MEMORY_USAGE_TARGET_LEVEL_NORMAL,
    };
    use windows_core::Interface;

    if let Some(window) = app.get_webview_window("main") {
        let _ = window.with_webview(move |wv| unsafe {
            if let Ok(core) = wv.controller().CoreWebView2() {
                if let Ok(core19) = core.cast::<ICoreWebView2_19>() {
                    let level = if low {
                        COREWEBVIEW2_MEMORY_USAGE_TARGET_LEVEL_LOW
                    } else {
                        COREWEBVIEW2_MEMORY_USAGE_TARGET_LEVEL_NORMAL
                    };
                    let _ = core19.SetMemoryUsageTargetLevel(level);
                }
            }
        });
    }
}

#[cfg(not(target_os = "windows"))]
pub fn set_webview_memory_usage_low(_app: &tauri::AppHandle, _low: bool) {}

pub fn refresh_efficiency_mode(app: &tauri::AppHandle) {
    let level = PERFORMANCE_MODE_LEVEL.load(Ordering::SeqCst);
    // Windows EcoQoS + WebView low-memory mode belong to the low tier only.
    // Medium and high must never be throttled by the system, even while the
    // window is minimized or in the background.
    let eco_enabled = level == 0;
    std::thread::spawn(move || {
        set_process_tree_efficiency_mode(eco_enabled);
    });
    set_webview_memory_usage_low(app, eco_enabled);
}

#[tauri::command]
fn set_performance_mode(app: tauri::AppHandle, mode: String) -> Result<(), String> {
    let level = match mode.trim().to_ascii_lowercase().as_str() {
        "low" => 0,
        "high" => 2,
        _ => 1,
    };
    PERFORMANCE_MODE_LEVEL.store(level, Ordering::SeqCst);
    refresh_efficiency_mode(&app);
    Ok(())
}

#[tauri::command]
fn set_efficiency_mode(app: tauri::AppHandle, enabled: bool) -> Result<(), String> {
    PERFORMANCE_MODE_LEVEL.store(if enabled { 0 } else { 1 }, Ordering::SeqCst);
    refresh_efficiency_mode(&app);
    Ok(())
}

#[tauri::command]
async fn fetch_artist_portrait(artist_name: String) -> Result<Option<String>, String> {
    let clean = artist_name.trim().to_string();
    if clean.len() < 2 {
        return Ok(None);
    }
    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(6))
        .user_agent("Spytify/1.4")
        .build()
        .map_err(|e| e.to_string())?;
    let Ok(res) = client
        .get("https://api.deezer.com/search/artist")
        .query(&[("q", clean.as_str()), ("limit", "5")])
        .send()
        .await
    else {
        return Ok(None);
    };
    if !res.status().is_success() {
        return Ok(None);
    }
    let Ok(json) = res.json::<serde_json::Value>().await else {
        return Ok(None);
    };
    let Some(items) = json.get("data").and_then(|d| d.as_array()) else {
        return Ok(None);
    };
    let clean_norm = clean.to_lowercase();
    let valid: Vec<(bool, u64, String)> = items
        .iter()
        .filter_map(|item| {
            let pic = item
                .get("picture_big")
                .or_else(|| item.get("picture_medium"))
                .and_then(|v| v.as_str())?
                .trim();
            if !pic.starts_with("http") || pic.contains("/images/artist//") {
                return None;
            }
            let exact = item
                .get("name")
                .and_then(|v| v.as_str())
                .map(|n| n.trim().to_lowercase() == clean_norm)
                .unwrap_or(false);
            let fans = item.get("nb_fan").and_then(|v| v.as_u64()).unwrap_or(0);
            Some((exact, fans, pic.to_string()))
        })
        .collect();
    if valid.is_empty() {
        return Ok(None);
    }
    let best = if valid.iter().any(|(exact, _, _)| *exact) {
        valid
            .into_iter()
            .filter(|(exact, _, _)| *exact)
            .max_by_key(|(_, fans, _)| *fans)
    } else {
        valid.into_iter().max_by_key(|(_, fans, _)| *fans)
    };
    Ok(best.map(|(_, _, pic)| pic))
}

#[tauri::command]
async fn resolve_track_artwork(
    title: String,
    artist: String,
    album: Option<String>,
) -> Result<Option<String>, String> {
    let clean_title = title.trim().to_string();
    let clean_artist = artist.trim().to_string();
    let clean_album = album.unwrap_or_default().trim().to_string();
    if clean_title.is_empty() {
        return Ok(None);
    }

    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(7))
        .user_agent("Spytify/1.4.7 (https://spytify.stream)")
        .build()
        .map_err(|e| e.to_string())?;

    let normalized_title = clean_title.to_lowercase();
    let normalized_artist = clean_artist.to_lowercase();
    let title_matches = |candidate: &str| {
        let value = candidate.to_lowercase();
        !normalized_title.is_empty()
            && (value == normalized_title
                || value.contains(&normalized_title)
                || normalized_title.contains(&value))
    };
    let artist_matches = |candidate: &str| {
        normalized_artist.is_empty()
            || candidate.to_lowercase().contains(&normalized_artist)
            || normalized_artist.contains(&candidate.to_lowercase())
    };

    // 1. Deezer: track search exposes album.cover_xl / cover_big.
    let deezer_query = format!(
        "track:\"{}\" artist:\"{}\"",
        clean_title.replace('"', " "),
        clean_artist.replace('"', " ")
    );
    if let Ok(res) = client
        .get("https://api.deezer.com/search")
        .query(&[("q", deezer_query.as_str()), ("limit", "8")])
        .send()
        .await
    {
        if res.status().is_success() {
            if let Ok(json) = res.json::<serde_json::Value>().await {
                let items = json
                    .get("data")
                    .and_then(|value| value.as_array())
                    .cloned()
                    .unwrap_or_default();
                let mut best: Option<(bool, bool, u64, String)> = None;
                for item in items {
                    let Some(candidate_title) = item.get("title").and_then(|v| v.as_str()) else {
                        continue;
                    };
                    let candidate_artist = item
                        .get("artist")
                        .and_then(|v| v.get("name"))
                        .and_then(|v| v.as_str())
                        .unwrap_or("");
                    let cover = item
                        .get("album")
                        .and_then(|v| v.get("cover_xl"))
                        .or_else(|| item.get("album").and_then(|v| v.get("cover_big")))
                        .and_then(|v| v.as_str())
                        .unwrap_or("")
                        .trim();
                    if !cover.starts_with("http") {
                        continue;
                    }
                    let exact_title = candidate_title.to_lowercase() == normalized_title;
                    let exact_artist = !normalized_artist.is_empty()
                        && candidate_artist.to_lowercase() == normalized_artist;
                    if !title_matches(candidate_title) || !artist_matches(candidate_artist) {
                        continue;
                    }
                    let rank = item
                        .get("rank")
                        .and_then(|v| v.as_u64())
                        .unwrap_or(0);
                    let candidate = (exact_title, exact_artist, rank, cover.to_string());
                    let is_better = match &best {
                        None => true,
                        Some(current) => {
                            (candidate.0, candidate.1, candidate.2)
                                > (current.0, current.1, current.2)
                        }
                    };
                    if is_better {
                        best = Some(candidate);
                    }
                }
                if let Some((_, _, _, cover)) = best {
                    return Ok(Some(cover));
                }
            }
        }
    }

    // 2. iTunes Search API fallback.
    let itunes_term = if clean_artist.is_empty() {
        clean_title.clone()
    } else {
        format!("{} {}", clean_artist, clean_title)
    };
    if let Ok(res) = client
        .get("https://itunes.apple.com/search")
        .query(&[
            ("term", itunes_term.as_str()),
            ("entity", "song"),
            ("limit", "8"),
        ])
        .send()
        .await
    {
        if res.status().is_success() {
            if let Ok(json) = res.json::<serde_json::Value>().await {
                let items = json
                    .get("results")
                    .and_then(|value| value.as_array())
                    .cloned()
                    .unwrap_or_default();
                for item in items {
                    let candidate_title = item
                        .get("trackName")
                        .and_then(|v| v.as_str())
                        .unwrap_or("");
                    let candidate_artist = item
                        .get("artistName")
                        .and_then(|v| v.as_str())
                        .unwrap_or("");
                    if !title_matches(candidate_title) || !artist_matches(candidate_artist) {
                        continue;
                    }
                    let raw = item
                        .get("artworkUrl100")
                        .and_then(|v| v.as_str())
                        .unwrap_or("")
                        .trim();
                    if raw.starts_with("http") {
                        return Ok(Some(raw.replace("100x100bb", "600x600bb")));
                    }
                }
            }
        }
    }

    // 3. MusicBrainz + Cover Art Archive fallback.
    let mb_query = if clean_artist.is_empty() {
        format!("recording:\"{}\"", clean_title.replace('"', " "))
    } else {
        format!(
            "recording:\"{}\" AND artist:\"{}\"",
            clean_title.replace('"', " "),
            clean_artist.replace('"', " ")
        )
    };
    if let Ok(res) = client
        .get("https://musicbrainz.org/ws/2/recording/")
        .query(&[("query", mb_query.as_str()), ("fmt", "json"), ("limit", "8")])
        .send()
        .await
    {
        if res.status().is_success() {
            if let Ok(json) = res.json::<serde_json::Value>().await {
                let recordings = json
                    .get("recordings")
                    .and_then(|value| value.as_array())
                    .cloned()
                    .unwrap_or_default();
                for recording in recordings {
                    let candidate_title = recording
                        .get("title")
                        .and_then(|v| v.as_str())
                        .unwrap_or("");
                    if !title_matches(candidate_title) {
                        continue;
                    }
                    let releases = recording
                        .get("releases")
                        .and_then(|value| value.as_array())
                        .cloned()
                        .unwrap_or_default();
                    for release in releases {
                        let Some(release_id) = release.get("id").and_then(|v| v.as_str()) else {
                            continue;
                        };
                        if !release_id.is_empty() {
                            return Ok(Some(format!(
                                "https://coverartarchive.org/release/{}/front-500",
                                release_id
                            )));
                        }
                    }
                }
            }
        }
    }

    // Album name can improve ambiguous artist-only lookups in future; keep it referenced
    // so callers can pass it without triggering an unused warning.
    let _ = clean_album;
    Ok(None)
}

// Stream URLs from yt-dlp stay valid for hours, so resolving the same video
// again (replay, next/previous, app restart within the window) can reuse the
// cached URL instead of spawning another helper process.
static YT_STREAM_CACHE: std::sync::OnceLock<
    std::sync::Mutex<std::collections::HashMap<String, (std::time::Instant, sources::youtube::YoutubeAudioStream)>>,
> = std::sync::OnceLock::new();
const YT_STREAM_CACHE_TTL: std::time::Duration = std::time::Duration::from_secs(3 * 60 * 60);
const YT_STREAM_CACHE_MAX: usize = 80;

fn yt_stream_cache() -> &'static std::sync::Mutex<std::collections::HashMap<String, (std::time::Instant, sources::youtube::YoutubeAudioStream)>> {
    YT_STREAM_CACHE.get_or_init(|| std::sync::Mutex::new(std::collections::HashMap::new()))
}

fn snutify_appdata_dir() -> std::path::PathBuf {
    #[cfg(target_os = "windows")]
    {
        let base = std::env::var("APPDATA")
            .map(std::path::PathBuf::from)
            .unwrap_or_else(|_| std::env::temp_dir());
        return base.join("snutify");
    }
    #[cfg(not(target_os = "windows"))]
    {
        let base = std::env::var("HOME")
            .map(std::path::PathBuf::from)
            .unwrap_or_else(|_| std::env::temp_dir());
        base.join(".spytify")
    }
}

fn stream_cache_file() -> std::path::PathBuf {
    snutify_appdata_dir().join("stream-url-cache.json")
}

fn hydrate_stream_cache(
    cache: &mut std::collections::HashMap<String, (std::time::Instant, sources::youtube::YoutubeAudioStream)>,
) {
    let path = stream_cache_file();
    let Ok(raw) = std::fs::read_to_string(&path) else { return; };
    let Ok(parsed) = serde_json::from_str::<serde_json::Value>(&raw) else { return; };
    let Some(entries) = parsed.as_object() else { return; };
    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);
    for (video_id, entry) in entries {
        let saved_at = entry.get("savedAt").and_then(|v| v.as_u64()).unwrap_or(0);
        if saved_at == 0 || now.saturating_sub(saved_at) >= YT_STREAM_CACHE_TTL.as_secs() {
            continue;
        }
        let Ok(stream) = serde_json::from_value::<sources::youtube::YoutubeAudioStream>(entry.get("stream").cloned().unwrap_or(serde_json::Value::Null)) else {
            continue;
        };
        let age = std::time::Duration::from_secs(now.saturating_sub(saved_at));
        let at = std::time::Instant::now().checked_sub(age).unwrap_or_else(std::time::Instant::now);
        cache.insert(video_id.clone(), (at, stream));
    }
}

fn persist_stream_cache(
    cache: &std::collections::HashMap<String, (std::time::Instant, sources::youtube::YoutubeAudioStream)>,
) {
    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);
    let mut out = serde_json::Map::new();
    for (video_id, (at, stream)) in cache.iter() {
        let age = at.elapsed().as_secs();
        let saved_at = now.saturating_sub(age);
        out.insert(
            video_id.clone(),
            serde_json::json!({ "savedAt": saved_at, "stream": stream }),
        );
    }
    let path = stream_cache_file();
    if let Some(parent) = path.parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    let tmp = path.with_extension("json.tmp");
    if std::fs::write(&tmp, serde_json::Value::Object(out).to_string()).is_ok() {
        let _ = std::fs::rename(&tmp, &path);
    }
}

#[tauri::command]
async fn resolve_youtube_music_stream(
    video_id: String,
    title: String,
    artist: String,
) -> Result<sources::youtube::YoutubeAudioStream, String> {
    {
        let mut cache_guard = yt_stream_cache().lock().ok();
        if let Some(cache_map) = cache_guard.as_mut() {
            if cache_map.is_empty() {
                hydrate_stream_cache(cache_map);
            }
        }
    }
    if let Ok(cache) = yt_stream_cache().lock() {
        if let Some((at, cached)) = cache.get(&video_id) {
            if at.elapsed() < YT_STREAM_CACHE_TTL {
                return Ok(cached.clone());
            }
        }
    }
    let stream = sources::youtube::resolve_youtube_music_stream(&video_id, &title, &artist).await?;
    if let Ok(mut cache) = yt_stream_cache().lock() {
        cache.retain(|_, (at, _)| at.elapsed() < YT_STREAM_CACHE_TTL);
        while cache.len() >= YT_STREAM_CACHE_MAX {
            let oldest = cache
                .iter()
                .min_by_key(|(_, (at, _))| *at)
                .map(|(key, _)| key.clone());
            match oldest {
                Some(key) => { cache.remove(&key); }
                None => break,
            }
        }
        cache.insert(video_id, (std::time::Instant::now(), stream.clone()));
        persist_stream_cache(&cache);
    }
    Ok(stream)
}

#[derive(serde::Serialize)]
struct YoutubeChannelVideo {
    video_id: String,
    title: String,
    author: String,
    thumbnail: String,
    published: String,
    url: String,
    is_live: bool,
}

fn decode_xml_entities(value: &str) -> String {
    value
        .replace("&amp;", "&")
        .replace("&quot;", "\"")
        .replace("&apos;", "'")
        .replace("&#39;", "'")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
}

fn xml_tag_text(block: &str, tag: &str) -> Option<String> {
    let open = format!("<{}>", tag);
    let close = format!("</{}>", tag);
    let start = block.find(&open)? + open.len();
    let end = block[start..].find(&close)? + start;
    Some(decode_xml_entities(block[start..end].trim()))
}

#[tauri::command]
async fn fetch_youtube_channel_avatar(channel: String) -> Result<String, String> {
    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(10))
        .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0 Safari/537.36")
        .build()
        .map_err(|e| e.to_string())?;
    let raw = channel.trim().trim_end_matches('/');
    if raw.is_empty() {
        return Err("Thiếu kênh YouTube.".to_string());
    }
    let url = if raw.starts_with("UC") && raw.len() == 24 {
        format!("https://www.youtube.com/channel/{}", raw)
    } else if raw.starts_with('@') {
        format!("https://www.youtube.com/{}", raw)
    } else {
        format!("https://www.youtube.com/@{}", raw)
    };
    let html = client
        .get(url)
        .header("Accept-Language", "en-US,en;q=0.9")
        .send()
        .await
        .map_err(|e| format!("Không mở được kênh YouTube: {}", e))?
        .text()
        .await
        .map_err(|e| format!("Không đọc được trang kênh: {}", e))?;

    let avatar = html
        .split("og:image\" content=\"")
        .nth(1)
        .and_then(|rest| rest.split('"').next())
        .or_else(|| {
            html.split("\"avatar\":{\"thumbnails\":[{\"url\":\"")
                .nth(1)
                .and_then(|rest| rest.split('"').next())
        })
        .map(decode_xml_entities)
        .filter(|url| url.starts_with("https://"));
    avatar.ok_or_else(|| "Không tìm thấy ảnh đại diện kênh.".to_string())
}

fn extract_yt_initial_data(html: &str) -> Option<serde_json::Value> {
    const MARKERS: [&str; 3] = [
        "var ytInitialData = ",
        "window[\"ytInitialData\"] = ",
        "ytInitialData = ",
    ];
    for marker in MARKERS {
        if let Some(idx) = html.find(marker) {
            let rest = &html[idx + marker.len()..];
            let mut stream = serde_json::Deserializer::from_str(rest).into_iter::<serde_json::Value>();
            if let Some(Ok(val)) = stream.next() {
                return Some(val);
            }
        }
    }
    None
}

fn collect_yt_videos_from_value(
    val: &serde_json::Value,
    fallback_author: &str,
    out: &mut Vec<YoutubeChannelVideo>,
    seen: &mut std::collections::HashSet<String>,
) {
    if out.len() >= 24 {
        return;
    }
    match val {
        serde_json::Value::Object(map) => {
            if let Some(lockup) = map.get("lockupViewModel").and_then(|v| v.as_object()) {
                let video_id = lockup
                    .get("contentId")
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .trim();
                if video_id.len() == 11 && seen.insert(video_id.to_string()) {
                    let meta = lockup
                        .get("metadata")
                        .and_then(|v| v.get("lockupMetadataViewModel"));
                    let title = meta
                        .and_then(|m| m.get("title"))
                        .and_then(|t| t.get("content"))
                        .and_then(|c| c.as_str())
                        .unwrap_or("YouTube video")
                        .trim()
                        .to_string();
                    let raw_block = serde_json::to_string(lockup).unwrap_or_default();
                    let is_live = raw_block.contains("THUMBNAIL_OVERLAY_BADGE_STYLE_LIVE")
                        || raw_block.contains("\"imageName\":\"LIVE\"")
                        || raw_block.contains("\"text\":\"LIVE\"");
                    let published = meta
                        .and_then(|m| m.get("metadata"))
                        .and_then(|m| m.get("contentMetadataViewModel"))
                        .and_then(|m| m.get("metadataRows"))
                        .and_then(|r| r.as_array())
                        .and_then(|rows| {
                            rows.iter()
                                .flat_map(|r| r.get("metadataParts").and_then(|p| p.as_array()).into_iter().flatten())
                                .filter_map(|p| p.get("text").and_then(|t| t.get("content")).and_then(|c| c.as_str()))
                                .last()
                        })
                        .unwrap_or("")
                        .to_string();
                    out.push(YoutubeChannelVideo {
                        url: format!("https://www.youtube.com/watch?v={}", video_id),
                        thumbnail: format!("https://i.ytimg.com/vi/{}/hqdefault.jpg", video_id),
                        video_id: video_id.to_string(),
                        title,
                        author: fallback_author.to_string(),
                        published,
                        is_live,
                    });
                }
                return;
            }
            if let Some(vr) = map.get("videoRenderer").and_then(|v| v.as_object()) {
                let video_id = vr
                    .get("videoId")
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .trim();
                if video_id.len() == 11 && seen.insert(video_id.to_string()) {
                    let title = vr
                        .get("title")
                        .and_then(|t| t.get("runs"))
                        .and_then(|r| r.as_array())
                        .and_then(|arr| arr.first())
                        .and_then(|x| x.get("text"))
                        .and_then(|s| s.as_str())
                        .or_else(|| vr.get("title").and_then(|t| t.get("simpleText")).and_then(|s| s.as_str()))
                        .unwrap_or("YouTube video")
                        .trim()
                        .to_string();
                    let raw_block = serde_json::to_string(vr).unwrap_or_default();
                    let is_live = raw_block.contains("\"style\":\"LIVE\"")
                        || raw_block.contains("\"overlayStyle\":\"LIVE\"")
                        || raw_block.contains("\"isLive\":true");
                    let published = vr
                        .get("publishedTimeText")
                        .and_then(|p| p.get("simpleText"))
                        .and_then(|s| s.as_str())
                        .unwrap_or("")
                        .to_string();
                    out.push(YoutubeChannelVideo {
                        url: format!("https://www.youtube.com/watch?v={}", video_id),
                        thumbnail: format!("https://i.ytimg.com/vi/{}/hqdefault.jpg", video_id),
                        video_id: video_id.to_string(),
                        title,
                        author: fallback_author.to_string(),
                        published,
                        is_live,
                    });
                }
                return;
            }
            for child in map.values() {
                collect_yt_videos_from_value(child, fallback_author, out, seen);
            }
        }
        serde_json::Value::Array(arr) => {
            for item in arr {
                collect_yt_videos_from_value(item, fallback_author, out, seen);
            }
        }
        _ => {}
    }
}

fn extract_yt_channel_videos_from_html(html: &str, fallback_author: &str) -> Vec<YoutubeChannelVideo> {
    let Some(root) = extract_yt_initial_data(html) else {
        return Vec::new();
    };
    let mut out = Vec::new();
    let mut seen = std::collections::HashSet::new();
    collect_yt_videos_from_value(&root, fallback_author, &mut out, &mut seen);
    out
}

#[tauri::command]
async fn fetch_youtube_channel_videos(channel: String) -> Result<Vec<YoutubeChannelVideo>, String> {
    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(12))
        .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0 Safari/537.36")
        .build()
        .map_err(|e| e.to_string())?;

    let raw = channel.trim().trim_end_matches('/').to_string();
    if raw.is_empty() {
        return Err("Thiếu kênh YouTube.".to_string());
    }

    let base_url = if raw.starts_with("UC") && raw.len() == 24 {
        format!("https://www.youtube.com/channel/{}", raw)
    } else {
        let handle = if raw.starts_with('@') {
            raw.clone()
        } else {
            format!("@{}", raw)
        };
        format!("https://www.youtube.com/{}", handle)
    };
    let fallback_author = raw.trim_start_matches('@').to_string();

    // Fetch /streams and /videos in parallel so live-first channels (e.g. Lofi Girl)
    // and regular upload channels both work even when YouTube's legacy RSS returns 503.
    let streams_url = format!("{}/streams", base_url);
    let videos_url = format!("{}/videos", base_url);
    let (streams_html, videos_html) = tokio::join!(
        fetch_youtube_page(&client, &streams_url),
        fetch_youtube_page(&client, &videos_url),
    );

    let mut merged: Vec<YoutubeChannelVideo> = Vec::new();
    let mut seen = std::collections::HashSet::new();

    if let Some(html) = streams_html.as_deref() {
        for item in extract_yt_channel_videos_from_html(html, &fallback_author) {
            if item.is_live && seen.insert(item.video_id.clone()) {
                merged.push(item);
            }
        }
    }
    if let Some(html) = videos_html.as_deref() {
        for item in extract_yt_channel_videos_from_html(html, &fallback_author) {
            if seen.insert(item.video_id.clone()) {
                merged.push(item);
            }
            if merged.len() >= 20 {
                break;
            }
        }
    }
    if merged.len() < 12 {
        if let Some(html) = streams_html.as_deref() {
            for item in extract_yt_channel_videos_from_html(html, &fallback_author) {
                if seen.insert(item.video_id.clone()) {
                    merged.push(item);
                }
                if merged.len() >= 20 {
                    break;
                }
            }
        }
    }
    if !merged.is_empty() {
        return Ok(merged);
    }

    // Fallback to YouTube Atom RSS if HTML scraping yields nothing.
    let mut channel_id = raw.clone();
    if !(channel_id.starts_with("UC") && channel_id.len() == 24) {
        let page = videos_html
            .or(streams_html)
            .unwrap_or_default();
        channel_id = page
            .split("\"externalId\":\"")
            .nth(1)
            .and_then(|rest| rest.split('"').next())
            .or_else(|| {
                page.split("\"channelId\":\"")
                    .nth(1)
                    .and_then(|rest| rest.split('"').next())
            })
            .filter(|id| id.starts_with("UC"))
            .map(|id| id.to_string())
            .ok_or_else(|| "Không tìm thấy ID kênh YouTube.".to_string())?;
    }

    let feed = client
        .get("https://www.youtube.com/feeds/videos.xml")
        .query(&[("channel_id", channel_id.as_str())])
        .send()
        .await
        .map_err(|e| format!("Không tải được RSS kênh: {}", e))?;
    if !feed.status().is_success() {
        return Err(format!("YouTube RSS trả về HTTP {}.", feed.status()));
    }
    let xml = feed
        .text()
        .await
        .map_err(|e| format!("Không đọc được RSS kênh: {}", e))?;

    let mut videos = Vec::new();
    for block in xml.split("<entry>").skip(1) {
        let entry = block.split("</entry>").next().unwrap_or(block);
        let video_id = xml_tag_text(entry, "yt:videoId").unwrap_or_default();
        if video_id.len() != 11 {
            continue;
        }
        let title = xml_tag_text(entry, "title").unwrap_or_else(|| "YouTube video".to_string());
        let published = xml_tag_text(entry, "published").unwrap_or_default();
        let author = xml_tag_text(entry, "name").unwrap_or_else(|| fallback_author.clone());
        let thumbnail = entry
            .split("<media:thumbnail")
            .nth(1)
            .and_then(|rest| rest.split("url=\"").nth(1))
            .and_then(|rest| rest.split('"').next())
            .map(decode_xml_entities)
            .unwrap_or_else(|| format!("https://i.ytimg.com/vi/{}/hqdefault.jpg", video_id));
        videos.push(YoutubeChannelVideo {
            url: format!("https://www.youtube.com/watch?v={}", video_id),
            video_id,
            title,
            author,
            thumbnail,
            published,
            is_live: false,
        });
        if videos.len() >= 15 {
            break;
        }
    }

    if videos.is_empty() {
        return Err("Kênh chưa có video công khai hoặc RSS đang bị chặn.".to_string());
    }
    Ok(videos)
}

#[derive(serde::Serialize)]
struct YoutubeChannelLive {
    video_id: String,
    title: String,
    thumbnail: String,
}

#[tauri::command]
async fn fetch_youtube_channel_live(channel: String) -> Result<Option<YoutubeChannelLive>, String> {
    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(12))
        .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0 Safari/537.36")
        .build()
        .map_err(|e| e.to_string())?;

    let raw = channel.trim().trim_end_matches('/');
    if raw.is_empty() {
        return Ok(None);
    }

    let (live_url, channel_url) = if raw.starts_with("UC") && raw.len() == 24 {
        (
            format!("https://www.youtube.com/channel/{}/live", raw),
            format!("https://www.youtube.com/channel/{}", raw),
        )
    } else {
        let handle = if raw.starts_with('@') {
            raw.to_string()
        } else {
            format!("@{}", raw)
        };
        (
            format!("https://www.youtube.com/{}/live", handle),
            format!("https://www.youtube.com/{}", handle),
        )
    };

    // 1) /live: a channel that is broadcasting right now serves its watch page,
    //    whose canonical URL points at the live video.
    let live_html = fetch_youtube_page(&client, &live_url).await.unwrap_or_default();
    let mut video_id = extract_canonical_watch_id(&live_html);
    let mut title = extract_og_title(&live_html);

    // 2) Fallback: the channel home page embeds a "LIVE now" video renderer.
    if video_id.is_none() {
        let channel_html = fetch_youtube_page(&client, &channel_url).await.unwrap_or_default();
        video_id = find_live_marked_video_id(&channel_html);
        if title.is_none() {
            title = extract_og_title(&channel_html);
        }
    }

    let Some(video_id) = video_id else {
        return Ok(None);
    };

    // 3) oEmbed is the most reliable source for the live stream title.
    let title = match title.filter(|t| !t.is_empty() && !t.eq_ignore_ascii_case("YouTube")) {
        Some(t) => t,
        None => fetch_youtube_oembed_title(&client, &video_id)
            .await
            .unwrap_or_else(|| "Livestream".to_string()),
    };

    Ok(Some(YoutubeChannelLive {
        thumbnail: format!("https://i.ytimg.com/vi/{}/hqdefault.jpg", video_id),
        video_id,
        title,
    }))
}

async fn fetch_youtube_page(client: &reqwest::Client, url: &str) -> Option<String> {
    let response = client
        .get(url)
        .header("Accept-Language", "en-US,en;q=0.9")
        .send()
        .await
        .ok()?;
    if !response.status().is_success() {
        return None;
    }
    response.text().await.ok()
}

fn extract_canonical_watch_id(html: &str) -> Option<String> {
    const MARKERS: [&str; 4] = [
        "rel=\"canonical\" href=\"https://www.youtube.com/watch?v=",
        "rel=\"canonical\" href=\"https://m.youtube.com/watch?v=",
        "itemprop=\"url\" href=\"https://www.youtube.com/watch?v=",
        "\"canonicalBaseUrl\":\"/watch?v=",
    ];
    for marker in MARKERS {
        if let Some(rest) = html.split(marker).nth(1) {
            let id: String = rest
                .chars()
                .take_while(|c| c.is_ascii_alphanumeric() || *c == '-' || *c == '_')
                .collect();
            if id.len() == 11 {
                return Some(id);
            }
        }
    }
    None
}

fn extract_og_title(html: &str) -> Option<String> {
    html.split("<meta property=\"og:title\" content=\"")
        .nth(1)
        .and_then(|rest| rest.split('"').next())
        .map(decode_xml_entities)
}

fn find_live_marked_video_id(html: &str) -> Option<String> {
    let mut search_from = 0usize;
    while let Some(pos) = html[search_from..].find("\"videoId\":\"") {
        let id_start = search_from + pos + "\"videoId\":\"".len();
        let rest = &html[id_start..];
        let id: String = rest
            .chars()
            .take_while(|c| c.is_ascii_alphanumeric() || *c == '-' || *c == '_')
            .collect();
        if id.len() == 11 {
            // The LIVE badge lives inside the same renderer object, shortly
            // after the videoId in the page JSON.
            let ctx_end = (id_start + 2400).min(html.len());
            let ctx = &html[id_start..ctx_end];
            let looks_live = ctx.contains("\"style\":\"LIVE\"")
                || ctx.contains("\"isLive\":true")
                || ctx.contains("\"overlayStyle\":\"LIVE\"")
                || ctx.contains("THUMBNAIL_OVERLAY_BADGE_STYLE_LIVE")
                || ctx.contains("LIVE NOW");
            if looks_live {
                return Some(id);
            }
        }
        search_from = id_start;
        if search_from >= html.len() {
            break;
        }
    }
    None
}

async fn fetch_youtube_oembed_title(client: &reqwest::Client, video_id: &str) -> Option<String> {
    let url = format!(
        "https://www.youtube.com/oembed?url=https://www.youtube.com/watch?v={}&format=json",
        video_id
    );
    let response = client.get(url).send().await.ok()?;
    if !response.status().is_success() {
        return None;
    }
    let value: serde_json::Value = response.json().await.ok()?;
    value
        .get("title")
        .and_then(|v| v.as_str())
        .map(decode_xml_entities)
}

#[tauri::command]
async fn check_youtube_embeddable(video_id: String) -> Result<bool, String> {
    sources::youtube::check_youtube_embeddable(&video_id).await
}

#[tauri::command]
async fn import_external_playlist(
    url: String,
) -> Result<sources::playlist_import::ImportedPlaylistMetadata, String> {
    sources::playlist_import::import_external_playlist(&url).await
}

#[tauri::command]
fn get_lan_stream_info() -> Option<String> {
    proxy::get_lan_stream_base_url()
}

#[tauri::command]
async fn resolve_audius_stream(url_or_id: String) -> Result<String, String> {
    let trimmed = url_or_id.trim();
    if trimmed.contains("/tracks/cidstream/") && trimmed.contains("signature=") {
        if proxy::is_allowed_upstream_stream_url(trimmed) {
            return Ok(trimmed.to_string());
        }
        return Err("Blocked unsafe Audius stream URL".to_string());
    }

    let client = reqwest::Client::builder()
        .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36")
        .redirect(reqwest::redirect::Policy::limited(10))
        .timeout(std::time::Duration::from_secs(10))
        .build()
        .map_err(|e| e.to_string())?;

    let stream_url = if trimmed.to_ascii_lowercase().starts_with("http") {
        if !proxy::is_allowed_upstream_stream_url(trimmed) {
            return Err("Blocked unsafe Audius stream URL".to_string());
        }
        trimmed.to_string()
    } else {
        if trimmed.is_empty()
            || trimmed.len() > 64
            || !trimmed
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
        {
            return Err("Invalid Audius track ID".to_string());
        }
        format!("https://api.audius.co/v1/tracks/{}/stream?app_name=Spytify", trimmed)
    };

    let res = client.get(&stream_url).send().await.map_err(|e| e.to_string())?;
    let final_url = res.url().as_str();
    if !proxy::is_allowed_upstream_stream_url(final_url) {
        return Err("Blocked unsafe Audius redirect target".to_string());
    }
    Ok(final_url.to_string())
}

#[tauri::command]
async fn scan_music_folder(folder_path: String) -> Result<Vec<Track>, String> {
    tokio::task::spawn_blocking(move || scanner::scan_folder(folder_path))
        .await
        .map_err(|e| format!("Scan folder task error: {}", e))
}

#[tauri::command]
async fn scan_music_files(file_paths: Vec<String>) -> Result<Vec<Track>, String> {
    tokio::task::spawn_blocking(move || scanner::scan_files(file_paths))
        .await
        .map_err(|e| format!("Scan files task error: {}", e))
}

#[tauri::command]
fn get_default_music_directories() -> Result<Vec<String>, String> {
    let mut dirs_list: Vec<String> = Vec::new();
    let mut push_unique = |p: std::path::PathBuf| {
        if p.exists() && p.is_dir() {
            let s = p.to_string_lossy().to_string();
            if !dirs_list.iter().any(|x| x.eq_ignore_ascii_case(&s)) {
                dirs_list.push(s);
            }
        }
    };

    if let Ok(profile) = std::env::var("USERPROFILE").or_else(|_| std::env::var("HOME")) {
        push_unique(std::path::PathBuf::from(profile).join("Music"));
    }
    push_unique(downloader::Downloader::get_default_download_dir());
    Ok(dirs_list)
}

#[tauri::command]
fn play_track(track: Track, state: State<'_, AudioPlayerManager>) -> Result<(), String> {
    if matches!(track.source, models::TrackSource::Local) {
        proxy::register_allowed_audio_file(&track.path_or_url);
    }
    state.play(track)
}

#[tauri::command]
async fn play_track_verified(
    track: Track,
    state: State<'_, AudioPlayerManager>,
) -> Result<(), String> {
    if matches!(track.source, models::TrackSource::Local) {
        proxy::register_allowed_audio_file(&track.path_or_url);
    }
    let mgr = state.inner().clone();
    tokio::task::spawn_blocking(move || mgr.play_checked(track))
        .await
        .map_err(|e| format!("Audio task error: {}", e))?
}

#[tauri::command]
fn pause_track(state: State<'_, AudioPlayerManager>) -> Result<(), String> {
    state.pause()
}

#[tauri::command]
fn resume_track(state: State<'_, AudioPlayerManager>) -> Result<(), String> {
    state.resume()
}

#[tauri::command]
fn stop_track(state: State<'_, AudioPlayerManager>) -> Result<(), String> {
    state.stop()
}

#[tauri::command]
fn set_volume(volume: f32, state: State<'_, AudioPlayerManager>) -> Result<(), String> {
    state.set_volume(volume)
}

#[tauri::command]
fn seek_track(position_secs: u64, state: State<'_, AudioPlayerManager>) -> Result<(), String> {
    state.seek(position_secs)
}

#[tauri::command]
fn get_playback_status(state: State<'_, AudioPlayerManager>) -> Result<PlaybackStatus, String> {
    Ok(state.get_status())
}

#[tauri::command]
async fn get_search_suggestions(query: String) -> Result<Vec<String>, String> {
    let clean = query.trim();
    if clean.is_empty() {
        return Ok(Vec::new());
    }

    let client = reqwest::Client::builder()
        .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36")
        .build()
        .map_err(|e| e.to_string())?;

    let res = client
        .get("https://suggestqueries.google.com/complete/search")
        .query(&[("client", "firefox"), ("ds", "yt"), ("q", clean)])
        .send()
        .await
        .map_err(|e| e.to_string())?;

    let val = res.json::<serde_json::Value>().await.map_err(|e| e.to_string())?;
    let mut suggestions = Vec::new();

    if let Some(arr) = val.get(1).and_then(|v| v.as_array()) {
        for item in arr {
            if let Some(s) = item.as_str() {
                suggestions.push(s.to_string());
            }
        }
    }

    Ok(suggestions)
}

/// Sinh danh sách "thể loại động" từ các từ khóa đang thịnh hành trên YouTube (autocomplete).
#[tauri::command]
async fn get_trending_keywords(language: Option<String>) -> Result<Vec<String>, String> {
    let lang = language.unwrap_or_else(|| "vi".to_string()).to_lowercase();
    let (hl, seeds): (&str, Vec<&str>) = match lang.as_str() {
        "vi" => ("vi", vec!["nhạc trending", "nhạc hot tiktok", "top hits", "remix", "nhạc chill"]),
        "ja" => ("ja", vec!["人気曲", "jpop", "ボカロ", "anime song", "top hits"]),
        "ko" => ("ko", vec!["인기 노래", "kpop", "top hits", "playlist", "remix"]),
        "zh-cn" => ("zh-CN", vec!["热门歌曲", "抖音 热歌", "top hits", "playlist", "remix"]),
        _ => ("en", vec!["trending songs", "viral tiktok songs", "top hits", "playlist", "remix"]),
    };

    let client = reqwest::Client::builder()
        .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36")
        .timeout(std::time::Duration::from_secs(6))
        .build()
        .map_err(|e| e.to_string())?;

    let futures = seeds.iter().map(|seed| {
        let client = client.clone();
        let seed = seed.to_string();
        let hl = hl.to_string();
        async move {
            let res = client
                .get("https://suggestqueries.google.com/complete/search")
                .query(&[("client", "firefox"), ("ds", "yt"), ("hl", hl.as_str()), ("q", seed.as_str())])
                .send()
                .await
                .ok()?;
            let val = res.json::<serde_json::Value>().await.ok()?;
            let arr = val.get(1)?.as_array()?.clone();
            Some(
                arr.into_iter()
                    .filter_map(|v| v.as_str().map(|s| s.trim().to_string()))
                    .filter(|s| !s.eq_ignore_ascii_case(&seed))
                    .collect::<Vec<String>>(),
            )
        }
    });

    let all = futures_util_join(futures).await;
    let banned = ["karaoke", "lyrics", "lyric", "reaction", "review", "hour", "giờ", "beat", "download", "mp3", "loi bai hat", "lời bài hát"];

    // Xen kẽ kết quả từ từng seed để chip đa dạng hơn
    let lists: Vec<Vec<String>> = all.into_iter().flatten().collect();
    let max_len = lists.iter().map(|l| l.len()).max().unwrap_or(0);
    let mut keywords: Vec<String> = Vec::new();
    for i in 0..max_len {
        for list in &lists {
            if let Some(k) = list.get(i) {
                let low = k.to_lowercase();
                if k.chars().count() < 3 || k.chars().count() > 32 { continue; }
                if banned.iter().any(|b| low.contains(b)) { continue; }
                if keywords.iter().any(|e| e.to_lowercase() == low) { continue; }
                keywords.push(k.clone());
            }
        }
    }
    keywords.truncate(10);
    Ok(keywords)
}

async fn futures_util_join<F, T>(futs: impl Iterator<Item = F>) -> Vec<T>
where
    F: std::future::Future<Output = T> + Send + 'static,
    T: Send + 'static,
{
    let handles: Vec<_> = futs.map(tokio::spawn).collect();
    let mut out = Vec::with_capacity(handles.len());
    for h in handles {
        if let Ok(v) = h.await {
            out.push(v);
        }
    }
    out
}

/// Auto-generated mixes (Daily/Weekly/Top Mix) must contain real songs only:
/// reject live broadcasts, 24/7 radio loops, podcasts and full-album uploads.
fn is_live_or_non_music_for_mix(title: &str, album: &str, duration_secs: u64) -> bool {
    if duration_secs == 0 {
        return true;
    }
    if is_non_music_video(title, album) {
        return true;
    }
    let combined = format!("{} {}", title, album).to_lowercase();
    const LIVE_MARKERS: &[&str] = &[
        "live stream",
        "livestream",
        "trực tiếp",
        "24/7",
        "lofi hip hop radio",
        "live radio",
        "radio 📚",
        "beats to relax",
        "podcast",
        "full album",
        "full soundtrack",
    ];
    LIVE_MARKERS.iter().any(|marker| combined.contains(marker))
}

#[tauri::command]
async fn get_artist_album_mix(
    artist: String,
    user_id: Option<String>,
    db: State<'_, DatabaseManager>,
) -> Result<ArtistMix, String> {
    let clean_artist = artist
        .split(',')
        .next()
        .unwrap_or(&artist)
        .split('&')
        .next()
        .unwrap_or(&artist)
        .split(" x ")
        .next()
        .unwrap_or(&artist)
        .split(" ft.")
        .next()
        .unwrap_or(&artist)
        .split(" feat.")
        .next()
        .unwrap_or(&artist)
        .trim()
        .to_string();

    let clean_lower = clean_artist.to_lowercase();
    let mut combined_tracks: Vec<SearchResult> = Vec::new();
    let mut seen_titles = std::collections::HashSet::new();
    let mut found_cover: Option<String> = None;

    // 1. Quét bài hát từ SQLite History và Favorites của tài khoản
    if let Some(uid) = user_id.as_deref().filter(|s| !s.is_empty()) {
        if let Ok(history) = db.get_history(uid, 120) {
            for item in history {
                if item.artist.to_lowercase().contains(&clean_lower) || item.track_title.to_lowercase().contains(&clean_lower) {
                    let norm_title = item.track_title.to_lowercase().trim().to_string();
                    if seen_titles.insert(norm_title) {
                        let parsed_cover = item.track_json.as_deref()
                            .and_then(|j| serde_json::from_str::<Track>(j).ok())
                            .and_then(|t| t.cover_art);
                        if found_cover.is_none() && parsed_cover.is_some() {
                            found_cover = parsed_cover.clone();
                        }
                        combined_tracks.push(SearchResult {
                            title: item.track_title,
                            artist: item.artist,
                            album: format!("{} Mix", clean_artist),
                            duration_secs: item.duration_secs,
                            source: match item.source.to_lowercase().as_str() {
                                "soundcloud" => models::TrackSource::SoundCloud,
                                "audius" => models::TrackSource::Audius,
                                _ => models::TrackSource::YouTube,
                            },
                            url_or_id: item.path_or_url.unwrap_or(item.track_id),
                            thumbnail: parsed_cover,
                        });
                    }
                }
            }
        }

        if let Ok(favs) = db.get_favorites(uid) {
            for t in favs {
                if t.artist.to_lowercase().contains(&clean_lower) || t.title.to_lowercase().contains(&clean_lower) {
                    let norm_title = t.title.to_lowercase().trim().to_string();
                    if seen_titles.insert(norm_title) {
                        if found_cover.is_none() && t.cover_art.is_some() {
                            found_cover = t.cover_art.clone();
                        }
                        combined_tracks.push(SearchResult {
                            title: t.title,
                            artist: t.artist,
                            album: format!("{} Mix", clean_artist),
                            duration_secs: t.duration_secs,
                            source: match t.source {
                                models::TrackSource::SoundCloud => models::TrackSource::SoundCloud,
                                models::TrackSource::Audius => models::TrackSource::Audius,
                                _ => models::TrackSource::YouTube,
                            },
                            url_or_id: t.path_or_url,
                            thumbnail: t.cover_art,
                        });
                    }
                }
            }
        }
    }

    // 2. Tìm kiếm các bài hát top hits của nghệ sĩ trên YouTube (Rust async task)
    let yt_query = format!("{} top songs official audio", clean_artist);
    let yt_res = tokio::time::timeout(
        tokio::time::Duration::from_millis(4000),
        sources::youtube::search_youtube(&yt_query)
    ).await;

    if let Ok(Ok(yt_tracks)) = yt_res {
        for t in yt_tracks {
            let norm_title = t.title.to_lowercase().trim().to_string();
            let allow_long = is_long_form_music(&t.title, &t.artist) || is_long_form_music(&clean_artist, "");
            if !is_non_music_video(&t.title, &t.artist)
                && (t.duration_secs >= 45 || (t.duration_secs == 0 && allow_long))
                && (t.duration_secs <= 900 || allow_long)
            {
                if seen_titles.insert(norm_title) {
                    if found_cover.is_none() && t.thumbnail.is_some() {
                        found_cover = t.thumbnail.clone();
                    }
                    combined_tracks.push(t);
                }
            }
            if combined_tracks.len() >= 25 {
                break;
            }
        }
    }

    // 3. Fallback thêm từ Audius nếu danh sách còn ít
    if combined_tracks.len() < 5 {
        if let Ok(audius_tracks) = sources::audius::search_audius(&clean_artist).await {
            for t in audius_tracks {
                let norm_title = t.title.to_lowercase().trim().to_string();
                if seen_titles.insert(norm_title) {
                    if found_cover.is_none() && t.thumbnail.is_some() {
                        found_cover = t.thumbnail.clone();
                    }
                    combined_tracks.push(t);
                }
                if combined_tracks.len() >= 25 {
                    break;
                }
            }
        }
    }

    // Drop live streams / radio / non-music uploads that leaked in through
    // history or favorites before building the mix playlist.
    combined_tracks.retain(|t| !is_live_or_non_music_for_mix(&t.title, &t.album, t.duration_secs));

    let track_count = combined_tracks.len();
    Ok(ArtistMix {
        artist: clean_artist.clone(),
        title: format!("{} Mix", clean_artist),
        description: format!("Tuyển tập những bài hát được nghe nhiều nhất của {}", clean_artist),
        cover_art: found_cover,
        track_count,
        tracks: combined_tracks,
    })
}

#[tauri::command]
async fn search_online(query: String, source: String) -> Result<Vec<SearchResult>, String> {
    let trimmed = query.trim();
    if sources::youtube::extract_youtube_url_id(trimmed).is_some() {
        return sources::youtube::search_youtube(trimmed).await;
    }
    if sources::soundcloud::is_soundcloud_url(trimmed) {
        return sources::soundcloud::resolve_soundcloud_url(trimmed).await;
    }
    if sources::audius::is_audius_url(trimmed) {
        return sources::audius::resolve_audius_url(trimmed).await;
    }

    match source.to_lowercase().as_str() {
        "youtube" => sources::youtube::search_youtube(&query).await,
        "audius" => sources::audius::search_audius(&query).await,
        "soundcloud" => sources::soundcloud::search_soundcloud(&query).await,
        _ => {
            let (yt_res, audius_res, sc_res) = tokio::join!(
                sources::youtube::search_youtube(&query),
                sources::audius::search_audius(&query),
                sources::soundcloud::search_soundcloud(&query),
            );
            let mut yt_iter = yt_res.unwrap_or_default().into_iter();
            let mut sc_iter = sc_res.unwrap_or_default().into_iter();
            let mut au_iter = audius_res.unwrap_or_default().into_iter();
            let mut results = Vec::new();
            loop {
                let mut progressed = false;
                for _ in 0..2 {
                    if let Some(item) = yt_iter.next() {
                        results.push(item);
                        progressed = true;
                    }
                }
                if let Some(item) = sc_iter.next() {
                    results.push(item);
                    progressed = true;
                }
                if let Some(item) = au_iter.next() {
                    results.push(item);
                    progressed = true;
                }
                if !progressed {
                    break;
                }
            }
            Ok(results)
        }
    }
}

#[tauri::command]
async fn get_trending_hits(category: String, force_refresh: Option<bool>) -> Result<Vec<SearchResult>, String> {
    sources::charts::get_realtime_trending_hits(&category, force_refresh.unwrap_or(false)).await
}

fn extract_core_song_title(raw_title: &str, artist: &str) -> String {
    let mut t = raw_title.trim().to_string();
    
    // If title is "Artist - Song Title", strip the artist part
    if let Some((_, song)) = t.split_once(" - ") {
        t = song.to_string();
    } else if let Some((_, song)) = t.split_once(" – ") {
        t = song.to_string();
    } else if let Some((_, song)) = t.split_once(" : ") {
        t = song.to_string();
    }

    // Strip out common clutter: (Official Video), [MV], (Lyric Video), feat., ft., etc.
    let patterns = [
        "(official", "[official", "(video", "[video", "(audio", "[audio",
        "(lyric", "[lyric", "(mv", "[mv", "(visualizer", "[visualizer",
        "(feat", "[feat", "(ft.", "[ft.", "(prod.", "[prod.", "official music video",
        "official audio", "official video", "lyrics", "full audio", "hd", "4k",
        "(edit", "[edit", "(remix", "[remix", "(cover", "[cover",
        "(slowed", "[slowed", "(sped up", "[sped up", "(tiktok", "[tiktok",
        "(live", "[live", "(acoustic", "[acoustic"
    ];

    let mut lower = t.to_lowercase();
    for p in patterns {
        if let Some(idx) = lower.find(p) {
            t.truncate(idx);
            lower.truncate(idx);
        }
    }

    // Remove artist name if it still lingers in title
    let art_lower = artist.to_lowercase();
    if !art_lower.is_empty() && lower.contains(&art_lower) {
        t = t.replace(artist, "");
    }

    let core = t.trim().trim_matches(|c: char| !c.is_alphanumeric()).trim().to_string();
    if core.is_empty() {
        raw_title.trim().to_string()
    } else {
        core
    }
}

fn is_long_form_music(title: &str, artist: &str) -> bool {
    let combined = format!("{} {}", title, artist).to_lowercase();
    const LONG_FORM_INDICATORS: &[&str] = &[
        // Ambient / Instrumental / Không lời
        "ambient", "soundscape", "atmospheric", "drone", "instrumental", "không lời", "khong loi",
        "hòa tấu", "hoa tau", "nhạc thiền", "nhac thien", "nhạc ngủ", "nhac ngu",
        "nhạc học bài", "nhac hoc bai", "nhạc thư giãn", "nhac thu gian", "nhạc chill", "nhac chill",
        // Lofi / Chill / Study / Sleep / Focus / Relax / Nature
        "lofi", "lo-fi", "lo fi", "chillhop", "chillout", "chill beats", "chill music",
        "study music", "sleep music", "focus music", "deep focus", "relaxing", "meditation",
        "healing", "binaural", "432hz", "528hz", "zen", "yoga", "rain sounds", "tiếng mưa",
        "white noise", "brown noise", "pink noise", "beats to", "coffee shop", "cafe music", "cafe jazz",
        // Classical / Piano / Jazz / Synthwave / OST / Mixes
        "piano", "guitar", "violin", "cello", "flute", "sáo trúc", "classical", "symphony",
        "concerto", "sonata", "nocturne", "orchestra", "jazz", "bossa nova", "synthwave",
        "retrowave", "vaporwave", "cyberpunk", "dungeon synth", "post-rock", "shoegaze",
        "soundtrack", "ost", "bgm", "dj set", "boiler room", "set nhạc", "nonstop",
        "vinahouse", "deep house", "progressive house", "techno", "trance", "dnb", "drum and bass",
        "full album", "continuous mix", "megamix", "mixtape", "nhạc tuyển chọn", "tuyển tập",
        "bolero", "nhạc xưa", "extended", "10 hour", "10 hours", "10 tiếng", "12 hour", "24/7", "radio",
    ];
    LONG_FORM_INDICATORS.iter().any(|&k| combined.contains(k))
}

fn is_non_music_video(title: &str, artist: &str) -> bool {
    let t = title.to_lowercase();
    let a = artist.to_lowercase();
    const NON_MUSIC_TITLE_INDICATORS: &[&str] = &[
        "walking tour", "food tour", "solo trip", "travel vlog", "city tour", "street food",
        "vlog", "du lịch", "chợ đồng xuân", "làm gì bây giờ",
        "podcast", "reaction", "interview", "phỏng vấn", "documentary", "phim tài liệu",
        "tutorial", "hướng dẫn", "unboxing", "gameplay", "walkthrough", "review phim",
        "tóm tắt phim", "bản tin", "thời sự", "mukbang",
        "cooking", "recipe", "news ",
    ];
    if NON_MUSIC_TITLE_INDICATORS.iter().any(|&k| t.contains(k)) {
        return true;
    }
    const NON_MUSIC_ARTIST_INDICATORS: &[&str] = &[
        "solo trip", "food tour", "walking", "travel", "vlog", "productions",
        "thế giới kỳ lạ", "documentary", "podcast", "news", "gaming",
    ];
    if NON_MUSIC_ARTIST_INDICATORS.iter().any(|&k| a.contains(k)) {
        return true;
    }
    let long_form = is_long_form_music(title, artist);
    const MUSIC_SIGNAL_INDICATORS: &[&str] = &[
        "official", "mv", "music video", "lyrics", "lyric", "audio", "topic",
        "vevo", "records", "soundtrack", "ost", "acoustic", "cover", "remix", "feat", "ft.",
    ];
    if t.contains("khám phá") && !long_form && !MUSIC_SIGNAL_INDICATORS.iter().any(|&k| t.contains(k) || a.contains(k)) {
        return true;
    }
    const CONDITIONAL_INDICATORS: &[&str] = &["livestream", "trực tiếp", "asmr"];
    if CONDITIONAL_INDICATORS.iter().any(|&k| t.contains(k)) && !long_form {
        return true;
    }
    false
}

#[tauri::command]
async fn get_related_tracks(title: String, artist: String) -> Result<Vec<SearchResult>, String> {
    let clean_artist = artist.trim();
    let clean_title = title.trim();
    let core_title = extract_core_song_title(clean_title, clean_artist);
    let core_lower = core_title.to_lowercase();
    let seed_is_long_form = is_long_form_music(clean_title, clean_artist);

    // 0. Instant in-memory cache check (0ms response)
    let cache_key = format!("{}::{}", clean_artist.to_lowercase(), core_lower);
    if let Ok(guard) = RELATED_CACHE.lock() {
        if let Some(map) = guard.as_ref() {
            if let Some(cached) = map.get(&cache_key) {
                if !cached.is_empty() {
                    return Ok(cached.clone());
                }
            }
        }
    }

    // 1. Fetch related music matching the artist and genre:
    let has_valid_artist = !clean_artist.is_empty() 
        && clean_artist.to_lowercase() != "unknown" 
        && !clean_artist.to_lowercase().contains("topic")
        && !clean_artist.to_lowercase().contains("vevo")
        && !clean_artist.to_lowercase().contains("records");

    // Query 1: Other top tracks by the SAME ARTIST or ambient/lofi mood
    let yt_query_artist = if seed_is_long_form {
        if has_valid_artist {
            format!("{} {} music", clean_artist, core_title)
        } else {
            format!("{} music", core_title)
        }
    } else if has_valid_artist {
        format!("{} songs official audio", clean_artist)
    } else {
        format!("{} songs official audio", core_title)
    };

    // Query 2: YouTube Music song radio / similar genre tracks
    let yt_query_genre = if seed_is_long_form {
        format!("{} mix", core_title)
    } else if has_valid_artist {
        format!("{} {} radio mix official", clean_artist, core_title)
    } else {
        format!("{} song radio official audio", core_title)
    };

    let sc_query = if has_valid_artist {
        format!("{} {}", clean_artist, core_title)
    } else {
        core_title.clone()
    };

    // Fast-path: YouTube is our primary provider (~200ms). Secondary sources get a 1500ms timeout.
    let yt_fut_artist = tokio::time::timeout(tokio::time::Duration::from_millis(3000), sources::youtube::search_youtube(&yt_query_artist));
    let yt_fut_genre = tokio::time::timeout(tokio::time::Duration::from_millis(3000), sources::youtube::search_youtube(&yt_query_genre));
    let sc_fut = tokio::time::timeout(tokio::time::Duration::from_millis(1500), sources::soundcloud::search_soundcloud(&sc_query));

    let (yt_res_artist, yt_res_genre, sc_res) = tokio::join!(yt_fut_artist, yt_fut_genre, sc_fut);

    let mut artist_tracks: Vec<SearchResult> = Vec::new();
    if let Ok(Ok(tracks)) = yt_res_artist { artist_tracks.extend(tracks); }

    let mut genre_tracks: Vec<SearchResult> = Vec::new();
    if let Ok(Ok(tracks)) = yt_res_genre { genre_tracks.extend(tracks); }

    let sc_list: Vec<SearchResult> = match sc_res {
        Ok(Ok(sc)) => sc,
        _ => Vec::new(),
    };

    // 2. Duration and Non-Music Filter (allowing 10h+ ambient/instrumental/lofi mixes):
    let filter_track = |r: &SearchResult| -> bool {
        let t = r.title.to_lowercase();
        // Skip if exact same title as current playing song
        if core_lower.len() >= 3 && t == core_lower {
            return false;
        }
        if is_non_music_video(&r.title, &r.artist) {
            return false;
        }
        if r.duration_secs > 0 && r.duration_secs < 45 {
            return false;
        }
        let allow_long = seed_is_long_form || is_long_form_music(&r.title, &r.artist);
        if r.duration_secs > 900 && !allow_long {
            return false;
        }
        true
    };

    artist_tracks.retain(filter_track);
    genre_tracks.retain(filter_track);

    // Keep SoundCloud only if it genuinely matches the artist or song, avoiding random noise
    let sc_filtered: Vec<SearchResult> = sc_list
        .into_iter()
        .filter(filter_track)
        .filter(|r| {
            let a_low = r.artist.to_lowercase();
            let t_low = r.title.to_lowercase();
            let artist_low = clean_artist.to_lowercase();
            !artist_low.is_empty() && (a_low.contains(&artist_low) || t_low.contains(&artist_low) || t_low.contains(&core_lower))
        })
        .collect();

    // Smart Interleaving:
    // Alternate same-artist hits with same-genre discovery tracks:
    // [Artist Song 1, Genre Song 1, Artist Song 2, Genre Song 2, SoundCloud Remix, ...]
    let mut combined: Vec<SearchResult> = Vec::new();
    let max_len = artist_tracks.len().max(genre_tracks.len()).max(sc_filtered.len());

    for i in 0..max_len {
        if i < artist_tracks.len() {
            combined.push(artist_tracks[i].clone());
        }
        if i < genre_tracks.len() {
            combined.push(genre_tracks[i].clone());
        }
        if i < sc_filtered.len() {
            combined.push(sc_filtered[i].clone());
        }
    }

    // Deduplicate by title similarity
    let mut unique: Vec<SearchResult> = Vec::new();
    for item in combined {
        let item_title_norm = item.title.trim().to_lowercase();
        if !unique.iter().any(|u| {
            let u_title_norm = u.title.trim().to_lowercase();
            u_title_norm == item_title_norm || u.url_or_id == item.url_or_id
        }) {
            unique.push(item);
        }
    }

    // 3. Keep highest-relevance hits first, gently shuffle remaining alternatives
    let mut prioritized: Vec<SearchResult> = Vec::new();
    if !unique.is_empty() {
        prioritized.push(unique.remove(0));
    }
    if !unique.is_empty() {
        prioritized.push(unique.remove(0));
    }

    use std::time::{SystemTime, UNIX_EPOCH};
    let seed = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis())
        .unwrap_or(42) as usize;

    if unique.len() > 1 {
        for i in (1..unique.len()).rev() {
            let j = (seed.wrapping_add(i * 7919)) % (i + 1);
            unique.swap(i, j);
        }
    }
    prioritized.extend(unique);

    if let Ok(mut guard) = RELATED_CACHE.lock() {
        let map = guard.get_or_insert_with(HashMap::new);
        if map.len() > 100 {
            map.clear();
        }
        map.insert(cache_key, prioritized.clone());
    }

    Ok(prioritized)
}

// ─── DATABASE & AUTH COMMANDS ────────────────────────────────────────────────

#[tauri::command]
fn auth_register(
    username: String,
    email: Option<String>,
    password: String,
    display_name: String,
    db: State<'_, DatabaseManager>,
) -> Result<User, String> {
    db.register(&username, email.as_deref(), &password, &display_name)
}

#[tauri::command]
fn auth_login(
    username: String,
    password: String,
    db: State<'_, DatabaseManager>,
) -> Result<User, String> {
    db.login(&username, &password)
}

#[tauri::command]
fn auth_google_login(
    google_id: String,
    email: String,
    display_name: String,
    avatar: Option<String>,
    db: State<'_, DatabaseManager>,
) -> Result<User, String> {
    db.google_login(&google_id, &email, &display_name, avatar.as_deref())
}

#[tauri::command]
async fn auth_start_google_oauth(
    custom_client_id: Option<String>,
    client_secret: Option<String>,
    db: State<'_, DatabaseManager>,
) -> Result<User, String> {
    oauth::perform_google_oauth(custom_client_id, client_secret, &db).await
}

#[tauri::command]
async fn oauth_prepare_callback_server(
    state: State<'_, oauth::OAuthCallbackState>,
) -> Result<String, String> {
    oauth::prepare_callback_server(&state).await
}

#[tauri::command]
async fn oauth_wait_for_callback(
    app: tauri::AppHandle,
    state: State<'_, oauth::OAuthCallbackState>,
) -> Result<oauth::OAuthCallbackResult, String> {
    let res = oauth::wait_for_callback(&state).await;
    if let Some(window) = app.get_webview_window("main") {
        let _ = window.show();
        let _ = window.unminimize();
        let _ = window.set_focus();
    }
    res
}

#[tauri::command]
fn auth_import_user(
    id: String,
    username: String,
    email: Option<String>,
    password_hash: String,
    salt: String,
    display_name: String,
    avatar: Option<String>,
    #[allow(unused_variables)] password_cipher: Option<String>,
    db: State<'_, DatabaseManager>,
) -> Result<User, String> {
    db.import_user(
        &id,
        &username,
        email.as_deref(),
        &password_hash,
        &salt,
        &display_name,
        avatar.as_deref(),
    )
}

#[tauri::command]
fn auth_get_recoverable_password(_user_id: String) -> Option<String> {
    None
}

#[tauri::command]
fn auth_setup_username_and_password(
    user_id: String,
    new_username: String,
    new_password: String,
    db: State<'_, DatabaseManager>,
) -> Result<(User, String, String), String> {
    db.setup_username_and_password(&user_id, &new_username, &new_password)
}

#[tauri::command]
fn auth_link_google_to_user(
    user_id: String,
    google_id: String,
    email: String,
    avatar: Option<String>,
    db: State<'_, DatabaseManager>,
) -> Result<User, String> {
    db.link_google_to_user(&user_id, &google_id, &email, avatar.as_deref())
}

#[tauri::command]
fn auth_hash_password(password: String, salt: String) -> String {
    DatabaseManager::hash_password(&password, &salt)
}

#[tauri::command]
fn auth_get_credentials(user_id: String, db: State<'_, DatabaseManager>) -> Option<(String, String)> {
    db.get_user_credentials(&user_id)
}

#[tauri::command]
fn auth_verify_password(
    user_id: String,
    password: String,
    db: State<'_, DatabaseManager>,
) -> bool {
    db.verify_password_for_user(&user_id, &password)
}

#[tauri::command]
fn auth_verify_password_hash(password: String, salt: String, password_hash: String) -> bool {
    DatabaseManager::verify_password(&password, &salt, &password_hash).0
}

#[tauri::command]
fn auth_set_two_factor(
    user_id: String,
    secret: String,
    enabled: bool,
    scope: Option<String>,
    db: State<'_, DatabaseManager>,
) -> Result<(), String> {
    db.set_two_factor(&user_id, &secret, enabled, scope.as_deref())
}

#[tauri::command]
fn auth_set_two_factor_scope(
    user_id: String,
    scope: String,
    db: State<'_, DatabaseManager>,
) -> Result<(), String> {
    db.set_two_factor_scope(&user_id, &scope)
}

#[tauri::command]
fn auth_get_user_2fa(
    user_id: String,
    db: State<'_, DatabaseManager>,
) -> Result<(bool, Option<String>, Option<String>), String> {
    db.get_user_2fa(&user_id)
}

#[tauri::command]
fn auth_check_2fa_by_identifier(
    identifier: String,
    db: State<'_, DatabaseManager>,
) -> Result<Option<(String, String, bool, Option<String>)>, String> {
    db.get_user_2fa_by_identifier(&identifier)
}

const MAX_JSON_FILE_BYTES: u64 = 15 * 1024 * 1024;

fn validate_json_file_path(raw: &str) -> Result<std::path::PathBuf, String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() || trimmed.starts_with(r"\\") || trimmed.starts_with("//") {
        return Err("Đường dẫn tệp JSON không hợp lệ.".to_string());
    }
    let path = std::path::PathBuf::from(trimmed);
    if path
        .components()
        .any(|c| matches!(c, std::path::Component::ParentDir))
    {
        return Err("Không cho phép truy cập đường dẫn chứa '..'.".to_string());
    }
    let ext_ok = path
        .extension()
        .and_then(|s| s.to_str())
        .map(|s| s.eq_ignore_ascii_case("json"))
        .unwrap_or(false);
    if !ext_ok {
        return Err("Chỉ hỗ trợ đọc/ghi tệp định dạng .json.".to_string());
    }
    Ok(path)
}

#[tauri::command]
fn save_text_file(path: String, content: String) -> Result<(), String> {
    let valid_path = validate_json_file_path(&path)?;
    if (content.len() as u64) > MAX_JSON_FILE_BYTES {
        return Err("Tệp JSON vượt quá giới hạn dung lượng 15 MB.".to_string());
    }
    std::fs::write(&valid_path, content).map_err(|e| e.to_string())
}

#[tauri::command]
fn read_text_file(path: String) -> Result<String, String> {
    let valid_path = validate_json_file_path(&path)?;
    let meta = std::fs::metadata(&valid_path).map_err(|e| e.to_string())?;
    if meta.len() > MAX_JSON_FILE_BYTES {
        return Err("Tệp JSON vượt quá giới hạn dung lượng 15 MB.".to_string());
    }
    std::fs::read_to_string(&valid_path).map_err(|e| e.to_string())
}

#[tauri::command]
fn auth_update_avatar(
    user_id: String,
    avatar: String,
    db: State<'_, DatabaseManager>,
) -> Result<(), String> {
    db.update_avatar(&user_id, &avatar)
}

#[tauri::command]
fn auth_update_password(
    user_id: String,
    new_password: String,
    db: State<'_, DatabaseManager>,
) -> Result<(String, String), String> {
    db.update_password(&user_id, &new_password)
}

#[tauri::command]
fn auth_delete_user(user_id: String, db: State<'_, DatabaseManager>) -> Result<(), String> {
    db.delete_user(&user_id)
}

#[tauri::command]
fn auth_get_current_user(
    user_id: String,
    db: State<'_, DatabaseManager>,
) -> Result<Option<User>, String> {
    db.get_user_by_id(&user_id)
}

#[tauri::command]
fn auth_get_saved_accounts(db: State<'_, DatabaseManager>) -> Result<Vec<User>, String> {
    db.get_all_local_users()
}

#[tauri::command]
fn db_get_favorites(
    user_id: String,
    db: State<'_, DatabaseManager>,
) -> Result<Vec<Track>, String> {
    db.get_favorites(&user_id)
}

#[tauri::command]
fn db_toggle_favorite(
    user_id: String,
    track: Track,
    db: State<'_, DatabaseManager>,
) -> Result<bool, String> {
    db.toggle_favorite(&user_id, &track)
}

#[tauri::command]
fn db_add_favorite(
    user_id: String,
    track: Track,
    db: State<'_, DatabaseManager>,
) -> Result<(), String> {
    db.add_favorite_if_missing(&user_id, &track)
}

#[tauri::command]
fn db_add_history(
    user_id: String,
    track: Track,
    db: State<'_, DatabaseManager>,
) -> Result<(), String> {
    db.add_history(&user_id, &track)
}

#[tauri::command]
fn db_get_history(
    user_id: String,
    limit: Option<u32>,
    db: State<'_, DatabaseManager>,
) -> Result<Vec<HistoryItem>, String> {
    db.get_history(&user_id, limit.unwrap_or(30))
}

#[tauri::command]
fn db_get_stats(
    user_id: String,
    db: State<'_, DatabaseManager>,
) -> Result<UserStats, String> {
    db.get_stats(&user_id)
}

#[tauri::command]
fn db_save_chat_image(
    id: String,
    url_or_key: String,
    base64_data: String,
    db: State<'_, DatabaseManager>,
) -> Result<(), String> {
    db.save_chat_image(&id, &url_or_key, &base64_data)
}

#[tauri::command]
fn db_get_chat_image(
    id_or_url: String,
    db: State<'_, DatabaseManager>,
) -> Result<Option<String>, String> {
    db.get_chat_image(&id_or_url)
}

#[tauri::command]
fn db_save_server_chat_message(
    id: String,
    server_id: String,
    channel_id: String,
    created_order: i64,
    message_json: String,
    max_messages: usize,
    db: State<'_, DatabaseManager>,
) -> Result<(), String> {
    db.save_server_chat_message(
        &id,
        &server_id,
        &channel_id,
        created_order,
        &message_json,
        max_messages,
    )
}

#[tauri::command]
fn db_get_server_chat_messages(
    server_id: String,
    max_messages: usize,
    db: State<'_, DatabaseManager>,
) -> Result<Vec<String>, String> {
    db.get_server_chat_messages(&server_id, max_messages)
}

#[tauri::command]
fn db_delete_server_chat_message(
    id: String,
    db: State<'_, DatabaseManager>,
) -> Result<(), String> {
    db.delete_server_chat_message(&id)
}

#[tauri::command]
fn db_delete_channel_messages(
    server_id: String,
    channel_id: String,
    db: State<'_, DatabaseManager>,
) -> Result<(), String> {
    db.delete_channel_chat_messages(&server_id, &channel_id)
}

#[tauri::command]
fn db_delete_server_messages(
    server_id: String,
    db: State<'_, DatabaseManager>,
) -> Result<(), String> {
    db.delete_all_server_chat_messages(&server_id)
}

#[tauri::command]
fn db_purge_expired_server_messages(
    server_id: String,
    hours: u32,
    db: State<'_, DatabaseManager>,
) -> Result<usize, String> {
    db.purge_expired_server_messages(&server_id, hours)
}

#[cfg(target_os = "windows")]
fn hide_screen_capture_bar() {
    use std::ffi::c_void;
    type BOOL = i32;
    type HWND = *mut c_void;
    type LPARAM = isize;
    type WNDENUMPROC = unsafe extern "system" fn(HWND, LPARAM) -> BOOL;

    extern "system" {
        fn EnumWindows(lpEnumFunc: WNDENUMPROC, lParam: LPARAM) -> BOOL;
        fn EnumChildWindows(hWndParent: HWND, lpEnumFunc: WNDENUMPROC, lParam: LPARAM) -> BOOL;
        fn GetWindowTextW(hWnd: HWND, lpString: *mut u16, nMaxCount: i32) -> i32;
        fn GetClassNameW(hWnd: HWND, lpClassName: *mut u16, nMaxCount: i32) -> i32;
        fn ShowWindow(hWnd: HWND, nCmdShow: i32) -> BOOL;
        fn SetWindowPos(
            hWnd: HWND,
            hWndInsertAfter: HWND,
            X: i32,
            Y: i32,
            cx: i32,
            cy: i32,
            uFlags: u32,
        ) -> BOOL;
    }

    const SW_HIDE: i32 = 0;
    const SWP_NOSIZE: u32 = 0x0001;
    const SWP_NOZORDER: u32 = 0x0004;
    const SWP_HIDEWINDOW: u32 = 0x0080;

    unsafe extern "system" fn enum_windows_callback(hwnd: HWND, _: LPARAM) -> BOOL {
        let mut class_buf = [0u16; 256];
        let class_len = GetClassNameW(hwnd, class_buf.as_mut_ptr(), 256);
        let class_name = String::from_utf16_lossy(&class_buf[..class_len as usize]);

        let mut title_buf = [0u16; 512];
        let title_len = GetWindowTextW(hwnd, title_buf.as_mut_ptr(), 512);
        let title = String::from_utf16_lossy(&title_buf[..title_len as usize]).to_lowercase();

        let is_target = class_name.contains("ScreenCaptureNotificationUI")
            || ((title.contains("tauri.localhost") || title.contains("localhost:1420"))
                && title.contains("sharing"));

        if is_target {
            ShowWindow(hwnd, SW_HIDE);
            SetWindowPos(hwnd, std::ptr::null_mut(), -9999, -9999, 0, 0, SWP_HIDEWINDOW | SWP_NOSIZE | SWP_NOZORDER);
        }

        unsafe extern "system" fn enum_child_callback(child: HWND, _: LPARAM) -> BOOL {
            let mut title_buf = [0u16; 512];
            let title_len = GetWindowTextW(child, title_buf.as_mut_ptr(), 512);
            let title = String::from_utf16_lossy(&title_buf[..title_len as usize]).to_lowercase();
            let is_target = title.contains("sharing")
                && (title.contains("tauri.localhost") || title.contains("localhost:1420"));
            if is_target {
                ShowWindow(child, SW_HIDE);
                SetWindowPos(child, std::ptr::null_mut(), -9999, -9999, 0, 0, SWP_HIDEWINDOW | SWP_NOSIZE | SWP_NOZORDER);
            }
            1
        }
        EnumChildWindows(hwnd, enum_child_callback, 0);

        1
    }

    unsafe {
        EnumWindows(enum_windows_callback, 0);
    }
}

#[cfg(not(target_os = "windows"))]
fn hide_screen_capture_bar() {}

#[tauri::command]
async fn hide_screen_share_notification() -> Result<(), String> {
    tokio::spawn(async {
        for _ in 0..40 {
            hide_screen_capture_bar();
            tokio::time::sleep(tokio::time::Duration::from_millis(250)).await;
        }
    });
    Ok(())
}

// ─── ON-DEVICE AI COMMANDS ───────────────────────────────────────────────────

#[tauri::command]
fn ai_train_model(
    user_id: String,
    db: State<'_, DatabaseManager>,
) -> Result<TrainingReport, String> {
    Ok(MusicAiEngine::train_model(&user_id, &db))
}

#[tauri::command]
fn ai_recommend_tracks(
    user_id: String,
    candidates: Vec<Track>,
    db: State<'_, DatabaseManager>,
) -> Result<Vec<RecommendationResult>, String> {
    Ok(MusicAiEngine::recommend(&user_id, &candidates, &db))
}

#[tauri::command]
fn ai_smart_dj_next(
    current_track: Track,
    candidates: Vec<Track>,
) -> Result<Option<Track>, String> {
    Ok(MusicAiEngine::smart_dj_next(&current_track, &candidates))
}

#[tauri::command]
fn get_default_download_directory() -> Result<String, String> {
    Ok(downloader::Downloader::get_default_download_dir().to_string_lossy().to_string())
}

#[tauri::command]
async fn download_track(
    track: Track,
    target_dir: Option<String>,
    mode: Option<String>,
    max_height: Option<u32>,
) -> Result<Track, String> {
    let download_mode = downloader::DownloadMode::from_opt(mode.as_deref());
    let downloaded =
        downloader::Downloader::download(&track, target_dir, download_mode, max_height).await?;
    proxy::register_allowed_audio_file(&downloaded.path_or_url);
    Ok(downloaded)
}

#[derive(serde::Serialize)]
struct CatalogTranscodeResult {
    path: String,
    file_name: String,
    mime_type: String,
    original_size_bytes: u64,
    size_bytes: u64,
}

#[derive(serde::Serialize)]
struct RenamedTrackInfo {
    title: String,
    artist: String,
}

#[tauri::command]
fn rename_local_track(
    path: String,
    new_title: String,
    new_artist: Option<String>,
) -> Result<RenamedTrackInfo, String> {
    let file_path = std::path::PathBuf::from(path.trim());
    if !file_path.is_file() {
        return Err("File không tồn tại.".to_string());
    }
    let ext = file_path
        .extension()
        .and_then(|value| value.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    if !["mp3", "m4a", "flac", "wav", "ogg", "opus", "aac", "mp4", "m4v", "mov", "webm", "mkv"]
        .contains(&ext.as_str())
    {
        return Err("Chỉ hỗ trợ đổi tên file audio/video.".to_string());
    }

    let title = new_title
        .trim()
        .replace(['\r', '\n'], " ")
        .chars()
        .take(200)
        .collect::<String>();
    if title.is_empty() {
        return Err("Tên bài không được để trống.".to_string());
    }

    let info = scanner::extract_track_info(&file_path)
        .ok_or_else(|| "Không đọc được metadata bài hát.".to_string())?;
    let artist = new_artist
        .unwrap_or_else(|| info.artist.clone())
        .trim()
        .replace(['\r', '\n'], " ")
        .chars()
        .take(200)
        .collect::<String>();
    let artist = if artist.is_empty() {
        info.artist.clone()
    } else {
        artist
    };
    scanner::write_metadata(&file_path, &title, &artist, &info.album, None)
        .map_err(|e| format!("Không ghi được thông tin bài hát: {}", e))?;
    Ok(RenamedTrackInfo { title, artist })
}

#[tauri::command]
async fn extract_audio_cover_data_url(path: String) -> Result<Option<String>, String> {
    use base64::Engine;
    use lofty::file::TaggedFileExt;
    use lofty::probe::Probe;

    let file_path = std::path::PathBuf::from(path.trim());
    if !file_path.is_file() {
        return Ok(None);
    }

    if let Ok(tagged) = Probe::open(&file_path).and_then(|probe| probe.read()) {
        let picture = tagged
            .primary_tag()
            .and_then(|tag| tag.pictures().first())
            .or_else(|| {
                tagged
                    .first_tag()
                    .and_then(|tag| tag.pictures().first())
            });
        if let Some(picture) = picture {
            if !picture.data().is_empty() {
                let mime = picture.mime_type().map(|m| m.as_str()).unwrap_or("image/jpeg");
                let encoded = base64::engine::general_purpose::STANDARD.encode(picture.data());
                return Ok(Some(format!("data:{};base64,{}", mime, encoded)));
            }
        }
    }

    let ffmpeg = downloader::Downloader::ensure_ffmpeg_available().await?;
    let output_dir = std::env::temp_dir().join("spytify_cover_extract");
    std::fs::create_dir_all(&output_dir)
        .map_err(|e| format!("Không tạo được thư mục tạm: {}", e))?;
    let output_path = output_dir.join(format!("cover-{}.jpg", uuid::Uuid::new_v4()));
    let mut command = tokio::process::Command::new(&ffmpeg);
    command
        .arg("-y")
        .arg("-i")
        .arg(&file_path)
        .args(["-map", "0:v:0", "-frames:v", "1", "-c:v", "mjpeg", "-q:v", "2"])
        .arg(&output_path)
        .stdin(std::process::Stdio::null())
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::null());

    #[cfg(target_os = "windows")]
    {
        command.creation_flags(0x08000000);
    }

    let success = tokio::time::timeout(std::time::Duration::from_secs(20), command.status())
        .await
        .ok()
        .and_then(|result| result.ok())
        .map(|status| status.success())
        .unwrap_or(false);

    if !success {
        let _ = std::fs::remove_file(&output_path);
        return Ok(None);
    }

    let bytes = std::fs::read(&output_path).unwrap_or_default();
    let _ = std::fs::remove_file(&output_path);
    if bytes.is_empty() {
        return Ok(None);
    }
    let encoded = base64::engine::general_purpose::STANDARD.encode(bytes);
    Ok(Some(format!("data:image/jpeg;base64,{}", encoded)))
}

#[tauri::command]
async fn transcode_catalog_upload(
    input_path: String,
    target: Option<String>,
) -> Result<CatalogTranscodeResult, String> {
    let source = std::path::PathBuf::from(input_path.trim());
    if !source.is_file() {
        return Err("File nguồn không tồn tại.".to_string());
    }

    let input_ext = source
        .extension()
        .and_then(|value| value.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    let target = target
        .unwrap_or_else(|| match input_ext.as_str() {
            "mp3" => "m4a".to_string(),
            "mp4" => "webm".to_string(),
            _ => String::new(),
        })
        .to_ascii_lowercase();

    let (extension, mime_type, codec_args): (&str, &str, &[&str]) = match target.as_str() {
        "m4a" => (
            "m4a",
            "audio/mp4",
            &["-vn", "-c:a", "aac", "-b:a", "160k", "-movflags", "+faststart"],
        ),
        "webm" => (
            "webm",
            "audio/webm",
            &["-vn", "-c:a", "libopus", "-b:a", "128k", "-f", "webm"],
        ),
        _ => return Err("Chỉ hỗ trợ chuyển MP3 → M4A hoặc MP4 → WebM.".to_string()),
    };

    let ffmpeg = downloader::Downloader::ensure_ffmpeg_available().await?;
    let output_dir = std::env::temp_dir().join("spytify_catalog_uploads");
    std::fs::create_dir_all(&output_dir)
        .map_err(|e| format!("Không tạo được thư mục tạm: {}", e))?;
    let file_name = format!("catalog-{}.{}", uuid::Uuid::new_v4(), extension);
    let output_path = output_dir.join(&file_name);

    let mut command = tokio::process::Command::new(&ffmpeg);
    command
        .arg("-y")
        .arg("-i")
        .arg(&source)
        .args(codec_args)
        .arg(&output_path)
        .stdin(std::process::Stdio::null())
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::piped());

    #[cfg(target_os = "windows")]
    {
        command.creation_flags(0x08000000);
    }

    let output = tokio::time::timeout(std::time::Duration::from_secs(900), command.output())
        .await
        .map_err(|_| "Quá thời gian chuyển mã (900s).".to_string())?
        .map_err(|e| format!("Không chạy được ffmpeg: {}", e))?;

    if !output.status.success() {
        let stderr = String::from_utf8_lossy(&output.stderr);
        let detail = stderr
            .lines()
            .rev()
            .find(|line| !line.trim().is_empty())
            .unwrap_or("ffmpeg thất bại");
        let _ = std::fs::remove_file(&output_path);
        return Err(format!("Chuyển mã thất bại: {}", detail));
    }

    let size_bytes = std::fs::metadata(&output_path)
        .map_err(|e| format!("Không đọc được file sau chuyển mã: {}", e))?
        .len();
    if size_bytes == 0 {
        let _ = std::fs::remove_file(&output_path);
        return Err("File chuyển mã rỗng.".to_string());
    }

    Ok(CatalogTranscodeResult {
        path: output_path.to_string_lossy().to_string(),
        file_name,
        mime_type: mime_type.to_string(),
        original_size_bytes: std::fs::metadata(&source).map(|m| m.len()).unwrap_or(0),
        size_bytes,
    })
}

#[tauri::command]
fn rust_ui_get_snapshot(
    user_id: Option<String>,
    local_tracks: Option<Vec<Track>>,
    rust_ui: State<'_, RustUiEngine>,
    audio: State<'_, AudioPlayerManager>,
    db: State<'_, DatabaseManager>,
) -> Result<RustUiSnapshot, String> {
    if let Some(uid) = user_id {
        rust_ui.sync_from_db(&db, &uid);
    }
    if let Some(locals) = local_tracks {
        rust_ui.set_local_tracks(locals);
    }
    Ok(rust_ui.snapshot(&audio))
}

#[tauri::command]
fn rust_ui_switch_tab(
    tab: String,
    rust_ui: State<'_, RustUiEngine>,
    audio: State<'_, AudioPlayerManager>,
) -> Result<RustUiSnapshot, String> {
    rust_ui.switch_tab(&tab);
    Ok(rust_ui.snapshot(&audio))
}

#[tauri::command]
fn rust_ui_filter(
    query: String,
    rust_ui: State<'_, RustUiEngine>,
    audio: State<'_, AudioPlayerManager>,
) -> Result<RustUiSnapshot, String> {
    rust_ui.set_search_query(&query);
    Ok(rust_ui.snapshot(&audio))
}

#[tauri::command]
async fn rust_ui_search_online(
    query: String,
    rust_ui: State<'_, RustUiEngine>,
    audio: State<'_, AudioPlayerManager>,
) -> Result<RustUiSnapshot, String> {
    let (yt_res, audius_res) = tokio::join!(
        sources::youtube::search_youtube(&query),
        sources::audius::search_audius(&query)
    );
    let mut combined = Vec::new();
    if let Ok(yt) = yt_res {
        combined.extend(yt);
    }
    if let Ok(au) = audius_res {
        combined.extend(au);
    }
    rust_ui.set_search_results(combined);
    Ok(rust_ui.snapshot(&audio))
}

#[tauri::command]
fn rust_ui_play_index(
    index: usize,
    rust_ui: State<'_, RustUiEngine>,
    audio: State<'_, AudioPlayerManager>,
) -> Result<Option<Track>, String> {
    if let Some(track) = rust_ui.get_track_by_index(index) {
        audio.play(track.clone())?;
        return Ok(Some(track));
    }
    Ok(None)
}

#[tauri::command]
fn rust_ui_toggle_play(
    rust_ui: State<'_, RustUiEngine>,
    audio: State<'_, AudioPlayerManager>,
) -> Result<RustUiSnapshot, String> {
    rust_ui.toggle_play(&audio);
    Ok(rust_ui.snapshot(&audio))
}

#[tauri::command]
fn rust_ui_next(
    rust_ui: State<'_, RustUiEngine>,
    audio: State<'_, AudioPlayerManager>,
) -> Result<RustUiSnapshot, String> {
    rust_ui.play_next(&audio);
    Ok(rust_ui.snapshot(&audio))
}

#[tauri::command]
fn rust_ui_prev(
    rust_ui: State<'_, RustUiEngine>,
    audio: State<'_, AudioPlayerManager>,
) -> Result<RustUiSnapshot, String> {
    rust_ui.play_prev(&audio);
    Ok(rust_ui.snapshot(&audio))
}

#[tauri::command]
fn rust_ui_set_volume(
    volume: f32,
    rust_ui: State<'_, RustUiEngine>,
    audio: State<'_, AudioPlayerManager>,
) -> Result<RustUiSnapshot, String> {
    rust_ui.set_volume(&audio, volume);
    Ok(rust_ui.snapshot(&audio))
}

#[tauri::command]
fn rust_ui_seek(
    seconds: u64,
    rust_ui: State<'_, RustUiEngine>,
    audio: State<'_, AudioPlayerManager>,
) -> Result<RustUiSnapshot, String> {
    rust_ui.seek(&audio, seconds);
    Ok(rust_ui.snapshot(&audio))
}

#[tauri::command]
fn rust_ui_toggle_favorite(
    user_id: String,
    track: Track,
    rust_ui: State<'_, RustUiEngine>,
    db: State<'_, DatabaseManager>,
    audio: State<'_, AudioPlayerManager>,
) -> Result<RustUiSnapshot, String> {
    rust_ui.toggle_favorite(&db, &user_id, track);
    Ok(rust_ui.snapshot(&audio))
}

#[tauri::command]
fn rust_ui_sort(
    sort_by: String,
    ascending: bool,
    rust_ui: State<'_, RustUiEngine>,
    audio: State<'_, AudioPlayerManager>,
) -> Result<RustUiSnapshot, String> {
    rust_ui.sort_tracks(&sort_by, ascending);
    Ok(rust_ui.snapshot(&audio))
}

#[tauri::command]
fn rust_sort_tracks(mut tracks: Vec<Track>, sort_by: String, ascending: bool) -> Vec<Track> {
    match sort_by.as_str() {
        "title" => {
            tracks.sort_by(|a, b| {
                let ord = a.title.to_lowercase().cmp(&b.title.to_lowercase());
                if ascending { ord } else { ord.reverse() }
            });
        }
        "artist" => {
            tracks.sort_by(|a, b| {
                let ord = a.artist.to_lowercase().cmp(&b.artist.to_lowercase());
                if ascending { ord } else { ord.reverse() }
            });
        }
        "duration" => {
            tracks.sort_by(|a, b| {
                let ord = a.duration_secs.cmp(&b.duration_secs);
                if ascending { ord } else { ord.reverse() }
            });
        }
        "source" => {
            tracks.sort_by(|a, b| {
                let ord = format!("{:?}", a.source).cmp(&format!("{:?}", b.source));
                if ascending { ord } else { ord.reverse() }
            });
        }
        _ => {}
    }
    tracks
}

#[tauri::command]
fn rust_filter_tracks(tracks: Vec<Track>, query: String) -> Vec<Track> {
    let q = query.trim().to_lowercase();
    if q.is_empty() {
        return tracks;
    }
    tracks
        .into_iter()
        .filter(|t| {
            t.title.to_lowercase().contains(&q)
                || t.artist.to_lowercase().contains(&q)
                || t.album.to_lowercase().contains(&q)
        })
        .collect()
}

#[tauri::command]
fn rust_dedup_tracks(tracks: Vec<Track>) -> Vec<Track> {
    let mut seen = std::collections::HashSet::new();
    let mut res = Vec::with_capacity(tracks.len());
    for t in tracks {
        let key = if !t.path_or_url.is_empty() {
            t.path_or_url.clone()
        } else {
            t.id.clone()
        };
        if seen.insert(key) {
            res.push(t);
        }
    }
    res
}

#[derive(serde::Serialize, serde::Deserialize, Clone, Debug)]
pub struct AppUpdateInfo {
    pub has_update: bool,
    pub current_version: String,
    pub latest_version: String,
    pub release_name: String,
    pub published_at: String,
    pub release_notes: String,
    pub download_url: String,
    pub release_url: String,
}

fn compare_semver(v1: &str, v2: &str) -> std::cmp::Ordering {
    let parse = |v: &str| -> Vec<u64> {
        v.trim_start_matches('v')
            .split(&['-', '+'][..])
            .next()
            .unwrap_or("")
            .split('.')
            .map(|s| s.parse::<u64>().unwrap_or(0))
            .collect()
    };

    let p1 = parse(v1);
    let p2 = parse(v2);
    let max_len = p1.len().max(p2.len());

    for i in 0..max_len {
        let n1 = p1.get(i).copied().unwrap_or(0);
        let n2 = p2.get(i).copied().unwrap_or(0);
        match n1.cmp(&n2) {
            std::cmp::Ordering::Equal => continue,
            other => return other,
        }
    }
    std::cmp::Ordering::Equal
}

async fn fallback_github_release_check(
    client: &reqwest::Client,
    current_version: &str,
) -> Result<AppUpdateInfo, String> {
    let fallback_url = "https://github.com/anhdangtutien/Spytify/releases/latest";
    let fallback_res = client
        .get(fallback_url)
        .send()
        .await
        .map_err(|e| format!("Không thể kết nối GitHub Releases: {}", e))?;

    if !fallback_res.status().is_success() {
        return Err(format!("GitHub Releases trả về mã lỗi: {}", fallback_res.status()));
    }

    let final_url = fallback_res.url().as_str().to_string();
    let raw_tag = final_url
        .split("/releases/tag/")
        .nth(1)
        .map(|s| s.split(&['?', '#', '/'][..]).next().unwrap_or("").trim())
        .unwrap_or("");

    if raw_tag.is_empty() {
        return Err("Không tìm thấy tag phiên bản mới từ GitHub Releases".to_string());
    }

    let clean_tag = raw_tag.trim_start_matches('v').to_string();
    let tag_name = if raw_tag.starts_with('v') {
        raw_tag.to_string()
    } else {
        format!("v{}", clean_tag)
    };

    let is_newer = compare_semver(&clean_tag, current_version) == std::cmp::Ordering::Greater;
    let download_url = if cfg!(target_os = "macos") {
        format!(
            "https://github.com/anhdangtutien/Spytify/releases/download/v{}/Spytify_{}_universal.dmg",
            clean_tag, clean_tag
        )
    } else {
        format!(
            "https://github.com/anhdangtutien/Spytify/releases/download/v{}/Spytify_{}_x64-setup.exe",
            clean_tag, clean_tag
        )
    };

    let asset_ready = if is_newer {
        client
            .head(&download_url)
            .send()
            .await
            .map(|r| r.status().is_success())
            .unwrap_or(false)
    } else {
        false
    };

    Ok(AppUpdateInfo {
        has_update: is_newer && asset_ready,
        current_version: format!("v{}", current_version),
        latest_version: tag_name,
        release_name: format!("Spytify v{}", clean_tag),
        published_at: String::new(),
        release_notes: String::new(),
        download_url,
        release_url: if final_url.contains("/releases/tag/") {
            final_url
        } else {
            fallback_url.to_string()
        },
    })
}

#[tauri::command]
async fn check_for_updates(_current_build_date: Option<String>) -> Result<AppUpdateInfo, String> {
    let client = reqwest::Client::builder()
        .user_agent("Spytify-Desktop-App/0.1.1")
        .timeout(std::time::Duration::from_secs(8))
        .build()
        .map_err(|e| e.to_string())?;

    let current_version = env!("CARGO_PKG_VERSION");

    let api_res = client
        .get("https://api.github.com/repos/anhdangtutien/Spytify/releases/latest")
        .header("Accept", "application/vnd.github.v3+json")
        .send()
        .await;

    let res = match api_res {
        Ok(r) if r.status().is_success() => r,
        _ => {
            return fallback_github_release_check(&client, current_version).await;
        }
    };

    let data: serde_json::Value = match res.json().await {
        Ok(val) => val,
        Err(_) => {
            return fallback_github_release_check(&client, current_version).await;
        }
    };

    let tag_name = data["tag_name"].as_str().unwrap_or("").to_string();
    let published_at = data["published_at"].as_str().unwrap_or("").to_string();
    let name = data["name"].as_str().unwrap_or("").to_string();
    let body = data["body"].as_str().unwrap_or("").to_string();
    let html_url = data["html_url"]
        .as_str()
        .unwrap_or("https://github.com/anhdangtutien/Spytify/releases")
        .to_string();

    let is_macos = cfg!(target_os = "macos");
    let target_asset = data["assets"].as_array().and_then(|arr| {
        if is_macos {
            arr.iter().find(|a| {
                a["name"]
                    .as_str()
                    .map(|n| n.to_lowercase().ends_with(".dmg"))
                    .unwrap_or(false)
            })
        } else {
            arr.iter()
                .find(|a| {
                    a["name"]
                        .as_str()
                        .map(|n| n.to_lowercase().ends_with("-setup.exe"))
                        .unwrap_or(false)
                })
                .or_else(|| {
                    arr.iter().find(|a| {
                        a["name"]
                            .as_str()
                            .map(|n| n.to_lowercase().ends_with(".exe"))
                            .unwrap_or(false)
                    })
                })
        }
    });

    let asset_updated_at = target_asset
        .and_then(|a| a["updated_at"].as_str().or_else(|| a["created_at"].as_str()))
        .unwrap_or("")
        .to_string();

    let download_url = target_asset
        .and_then(|a| a["browser_download_url"].as_str())
        .unwrap_or(&html_url)
        .to_string();

    let current_version = env!("CARGO_PKG_VERSION");
    let clean_tag = tag_name.trim_start_matches('v').to_string();

    // Prioritize the actual platform binary asset update timestamp
    let effective_remote_date = if !asset_updated_at.is_empty() {
        asset_updated_at
    } else {
        published_at
    };

    let cmp = compare_semver(&clean_tag, current_version);
    let is_newer_version = cmp == std::cmp::Ordering::Greater;

    // Chỉ thông báo có cập nhật khi phiên bản trên GitHub thực sự lớn hơn phiên bản hiện tại
    // và file cài đặt cho đúng hệ điều hành (.exe trên Windows, .dmg trên macOS) đã sẵn sàng
    let has_update = is_newer_version && target_asset.is_some();

    Ok(AppUpdateInfo {
        has_update,
        current_version: format!("v{}", current_version),
        latest_version: tag_name,
        release_name: if name.is_empty() {
            format!("Spytify v{}", clean_tag)
        } else {
            name
        },
        published_at: effective_remote_date,
        release_notes: body,
        download_url,
        release_url: html_url,
    })
}

#[derive(serde::Serialize, Clone)]
struct UpdateProgressPayload {
    percentage: u32,
    downloaded_bytes: u64,
    total_bytes: u64,
    downloaded_mb: String,
    total_mb: String,
}

fn is_trusted_update_url(raw: &str) -> bool {
    let trimmed = raw.trim();
    if trimmed.is_empty()
        || !trimmed.starts_with("https://github.com/anhdangtutien/Spytify/releases/download/")
        || trimmed.contains("..")
        || trimmed.contains('\\')
        || trimmed.contains('@')
        || trimmed.chars().any(|c| c.is_whitespace() || c.is_control())
    {
        return false;
    }
    let path_only = trimmed.split(&['?', '#'][..]).next().unwrap_or("");
    let lower = path_only.to_lowercase();
    lower.ends_with(".exe") || lower.ends_with(".msi") || lower.ends_with(".dmg")
}

fn is_trusted_redirect_host(host: &str) -> bool {
    matches!(
        host.to_ascii_lowercase().as_str(),
        "github.com" | "objects.githubusercontent.com" | "release-assets.githubusercontent.com"
    )
}

fn is_trusted_checksum_url(raw: &str) -> bool {
    let trimmed = raw.trim();
    if trimmed.is_empty()
        || !trimmed.starts_with("https://github.com/anhdangtutien/Spytify/releases/download/")
        || trimmed.contains("..")
        || trimmed.contains('\\')
        || trimmed.contains('@')
        || trimmed.chars().any(|c| c.is_whitespace() || c.is_control())
    {
        return false;
    }
    let path_only = trimmed.split(&['?', '#'][..]).next().unwrap_or("");
    let lower = path_only.to_lowercase();
    lower.ends_with("/sha256sums-windows.txt") || lower.ends_with("/sha256sums-macos.txt")
}

fn hmac_sha256_hex(secret: &[u8], message: &[u8]) -> String {
    use sha2::Digest;

    let mut key_block = [0u8; 64];
    if secret.len() > 64 {
        let hashed = sha2::Sha256::digest(secret);
        key_block[..32].copy_from_slice(&hashed);
    } else {
        key_block[..secret.len()].copy_from_slice(secret);
    }

    let mut o_key_pad = [0x5cu8; 64];
    let mut i_key_pad = [0x36u8; 64];
    for i in 0..64 {
        o_key_pad[i] ^= key_block[i];
        i_key_pad[i] ^= key_block[i];
    }

    let mut inner = sha2::Sha256::new();
    inner.update(&i_key_pad);
    inner.update(message);
    let inner_hash = inner.finalize();

    let mut outer = sha2::Sha256::new();
    outer.update(&o_key_pad);
    outer.update(&inner_hash);
    format!("{:x}", outer.finalize())
}

#[tauri::command]
fn sign_client_attestation(method: String, path: String) -> Option<(String, String)> {
    let raw_secret = option_env!("SPYTIFY_CLIENT_ATTEST_SECRET")?;
    let secret = raw_secret.trim();
    if secret.is_empty() {
        return None;
    }
    let ts = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .ok()?
        .as_secs();
    let msg = format!("{}:{}:{}", ts, method.trim().to_uppercase(), path.trim());
    let sig = hmac_sha256_hex(secret.as_bytes(), msg.as_bytes());
    Some((ts.to_string(), sig))
}

fn parse_sha256sums_for_file(sums_text: &str, filename: &str) -> Option<String> {
    let target_name = filename
        .rsplit(&['/', '\\'][..])
        .next()
        .unwrap_or(filename)
        .trim()
        .to_ascii_lowercase();
    if target_name.is_empty() {
        return None;
    }

    for raw_line in sums_text.lines() {
        let line = raw_line.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let mut parts = line.split_whitespace();
        let hash_part = match parts.next() {
            Some(h) => h.trim(),
            None => continue,
        };
        if hash_part.len() != 64 || !hash_part.chars().all(|c| c.is_ascii_hexdigit()) {
            continue;
        }
        if let Some(file_part) = parts.next() {
            let clean_file = file_part
                .trim_start_matches('*')
                .rsplit(&['/', '\\'][..])
                .next()
                .unwrap_or("")
                .trim()
                .to_ascii_lowercase();
            if clean_file == target_name {
                return Some(hash_part.to_ascii_lowercase());
            }
        }
    }
    None
}

#[tauri::command]
async fn download_and_install_update(
    app: tauri::AppHandle,
    download_url: String,
    expected_sha256: Option<String>,
) -> Result<(), String> {
    use std::io::Write;
    use tauri::Emitter;

    if download_url.is_empty() {
        return Err("Đường dẫn tải bản cập nhật không hợp lệ.".to_string());
    }

    let client = reqwest::Client::builder()
        .user_agent("Spytify-Desktop-App/1.3.7")
        .timeout(std::time::Duration::from_secs(600))
        .build()
        .map_err(|e| e.to_string())?;

    // Only accept official GitHub Releases binaries from anhdangtutien/Spytify.
    let is_macos = cfg!(target_os = "macos");
    let mut resolved_url = download_url.trim().to_string();
    let lower_url = resolved_url.to_lowercase();
    let matches_platform = if is_macos {
        lower_url.ends_with(".dmg")
    } else {
        lower_url.ends_with(".exe") || lower_url.ends_with(".msi")
    };
    if !is_trusted_update_url(&resolved_url) || !matches_platform {
        if let Ok(api_res) = client
            .get("https://api.github.com/repos/anhdangtutien/Spytify/releases/latest")
            .header("Accept", "application/vnd.github.v3+json")
            .send()
            .await
        {
            if let Ok(data) = api_res.json::<serde_json::Value>().await {
                if let Some(assets) = data["assets"].as_array() {
                    let found_asset = if is_macos {
                        assets.iter().find(|a| {
                            a["name"]
                                .as_str()
                                .map(|n| n.to_lowercase().ends_with(".dmg"))
                                .unwrap_or(false)
                        })
                    } else {
                        assets
                            .iter()
                            .find(|a| {
                                a["name"]
                                    .as_str()
                                    .map(|n| n.to_lowercase().ends_with("-setup.exe"))
                                    .unwrap_or(false)
                            })
                            .or_else(|| {
                                assets.iter().find(|a| {
                                    a["name"]
                                        .as_str()
                                        .map(|n| n.to_lowercase().ends_with(".exe"))
                                        .unwrap_or(false)
                                })
                            })
                    };
                    if let Some(asset_url) = found_asset.and_then(|a| a["browser_download_url"].as_str()) {
                        resolved_url = asset_url.to_string();
                    }
                }
            }
        }
    }

    if !is_trusted_update_url(&resolved_url) {
        return Err("Nguồn tải bản cập nhật không hợp lệ — chỉ chấp nhận bản phát hành chính thức từ GitHub Spytify.".to_string());
    }

    let mut res = client
        .get(&resolved_url)
        .header("Accept", "application/octet-stream")
        .header("Cache-Control", "no-cache")
        .header("Pragma", "no-cache")
        .send()
        .await
        .map_err(|e| format!("Không thể kết nối tải bản cập nhật: {}", e))?;

    let final_url = res.url();
    if final_url.scheme() != "https" || !final_url.host_str().map(is_trusted_redirect_host).unwrap_or(false) {
        return Err("Chuyển hướng tải cập nhật không hợp lệ và đã bị chặn vì lý do bảo mật.".to_string());
    }

    if !res.status().is_success() {
        return Err(format!("Lỗi máy chủ tải file (HTTP {})", res.status()));
    }

    let total_bytes = res.content_length().unwrap_or(0);
    let temp_dir = std::env::temp_dir();
    let dest_filename = if is_macos {
        "Spytify_Update.dmg"
    } else if resolved_url.to_lowercase().ends_with(".msi") {
        "Spytify_Update_Setup.msi"
    } else {
        "Spytify_Update_Setup.exe"
    };
    let dest_path = temp_dir.join(dest_filename);

    let mut file = std::fs::File::create(&dest_path)
        .map_err(|e| format!("Không thể tạo file tạm trong ổ đĩa: {}", e))?;

    let mut downloaded: u64 = 0;
    let mut last_percent: u32 = 0;
    let mut magic_header: Vec<u8> = Vec::with_capacity(2);
    use sha2::Digest;
    let mut sha_hasher = sha2::Sha256::new();

    while let Some(chunk) = res.chunk().await.map_err(|e| format!("Lỗi khi đang tải file: {}", e))? {
        if magic_header.len() < 2 {
            for &b in chunk.iter() {
                if magic_header.len() < 2 {
                    magic_header.push(b);
                }
            }
        }
        sha_hasher.update(&chunk);
        file.write_all(&chunk)
            .map_err(|e| format!("Lỗi ghi file vào ổ đĩa: {}", e))?;
        downloaded += chunk.len() as u64;

        if total_bytes > 0 {
            let percentage = ((downloaded as f64 / total_bytes as f64) * 100.0) as u32;
            if percentage != last_percent {
                last_percent = percentage;
                let payload = UpdateProgressPayload {
                    percentage,
                    downloaded_bytes: downloaded,
                    total_bytes,
                    downloaded_mb: format!("{:.1}", downloaded as f64 / 1_048_576.0),
                    total_mb: format!("{:.1}", total_bytes as f64 / 1_048_576.0),
                };
                let _ = app.emit("update-download-progress", payload);
            }
        }
    }

    file.flush()
        .map_err(|e| format!("Lỗi hoàn tất file cập nhật: {}", e))?;
    drop(file);

    let actual_sha256 = format!("{:x}", sha_hasher.finalize());

    // Verify downloaded installer matches target platform format
    if is_macos {
        // Reject tiny payloads or HTML error pages instead of a real .dmg image
        if downloaded < 500_000 || magic_header.starts_with(b"<") {
            let _ = std::fs::remove_file(&dest_path);
            return Err("Bản cập nhật macOS (.dmg) đang được hệ thống đóng gói trên máy chủ. Vui lòng thử lại sau ít phút!".to_string());
        }
    } else if !resolved_url.to_lowercase().ends_with(".msi") {
        // Verify Windows PE executable ("MZ" header)
        if magic_header.len() < 2 || magic_header[0] != 0x4D || magic_header[1] != 0x5A {
            let _ = std::fs::remove_file(&dest_path);
            return Err("Bản cập nhật đang được hệ thống đóng gói trên máy chủ. Vui lòng thử lại sau ít phút!".to_string());
        }
    }

    // Verify SHA-256 against caller-supplied hash or sibling SHA256SUMS asset when published
    let mut resolved_expected_sha256 = expected_sha256
        .as_deref()
        .map(|s| s.trim().to_ascii_lowercase())
        .filter(|s| s.len() == 64 && s.chars().all(|c| c.is_ascii_hexdigit()));

    if resolved_expected_sha256.is_none() {
        let path_without_query = resolved_url.split(&['?', '#'][..]).next().unwrap_or("");
        if let Some((base_dir, asset_filename)) = path_without_query.rsplit_once('/') {
            let sums_name = if is_macos {
                "SHA256SUMS-macos.txt"
            } else {
                "SHA256SUMS-windows.txt"
            };
            let sums_url = format!("{}/{}", base_dir, sums_name);
            if is_trusted_checksum_url(&sums_url) {
                if let Ok(sums_res) = client
                    .get(&sums_url)
                    .timeout(std::time::Duration::from_secs(8))
                    .send()
                    .await
                {
                    let sums_redirect_ok = sums_res.url().scheme() == "https"
                        && sums_res
                            .url()
                            .host_str()
                            .map(is_trusted_redirect_host)
                            .unwrap_or(false);
                    if sums_res.status().is_success() && sums_redirect_ok {
                        if let Ok(sums_text) = sums_res.text().await {
                            resolved_expected_sha256 =
                                parse_sha256sums_for_file(&sums_text, asset_filename);
                        }
                    }
                }
            }
        }
    }

    let expected_hex = resolved_expected_sha256.ok_or_else(|| {
        let _ = std::fs::remove_file(&dest_path);
        "Không thể xác minh mã SHA-256 của bản cập nhật từ máy chủ phát hành — đã hủy cài đặt để đảm bảo an toàn!".to_string()
    })?;
    if actual_sha256 != expected_hex {
        let _ = std::fs::remove_file(&dest_path);
        return Err("Mã kiểm tra SHA-256 của bản cập nhật không khớp — đã hủy cài đặt vì lý do bảo mật!".to_string());
    }

    let _ = app.emit("update-download-progress", UpdateProgressPayload {
        percentage: 100,
        downloaded_bytes: downloaded,
        total_bytes: downloaded,
        downloaded_mb: format!("{:.1}", downloaded as f64 / 1_048_576.0),
        total_mb: format!("{:.1}", downloaded as f64 / 1_048_576.0),
    });

    #[cfg(target_os = "windows")]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x08000000;

        let current_exe = std::env::current_exe()
            .unwrap_or_else(|_| std::path::PathBuf::from("Spytify.exe"));
        let current_pid = std::process::id();
        let dest_str = dest_path.to_string_lossy().replace('\'', "''");
        let exe_str = current_exe.to_string_lossy().replace('\'', "''");

        // Silent in-place update (/S /UPDATE): waits for current app to exit, silently updates in-place without uninstall prompts, then relaunches app
        let ps_script = format!(
            "for ($i = 0; $i -lt 40; $i++) {{ if (-not (Get-Process -Id {pid} -ErrorAction SilentlyContinue)) {{ break }}; Start-Sleep -Milliseconds 250 }}; \
             Start-Sleep -Milliseconds 300; \
             Start-Process -FilePath '{installer}' -ArgumentList '/S', '/UPDATE' -Wait; \
             Start-Sleep -Milliseconds 300; \
             Start-Process -FilePath '{exe}'",
            pid = current_pid,
            installer = dest_str,
            exe = exe_str
        );

        std::process::Command::new("powershell")
            .args(["-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden", "-Command", &ps_script])
            .creation_flags(CREATE_NO_WINDOW)
            .spawn()
            .map_err(|e| format!("Không thể khởi chạy bộ cài đặt tự động: {}", e))?;

        let app_handle = app.clone();
        tokio::spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(400)).await;
            app_handle.exit(0);
        });
    }

    #[cfg(not(target_os = "windows"))]
    {
        let _ = std::process::Command::new("open").arg(&dest_path).spawn();
    }

    Ok(())
}

#[tauri::command]
fn get_launch_on_startup() -> Result<bool, String> {
    #[cfg(target_os = "windows")]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x08000000;
        let output = std::process::Command::new("reg")
            .args([
                "query",
                r"HKCU\Software\Microsoft\Windows\CurrentVersion\Run",
                "/v",
                "Spytify",
            ])
            .creation_flags(CREATE_NO_WINDOW)
            .output()
            .map_err(|e| format!("Không thể kiểm tra Registry Windows: {}", e))?;
        return Ok(output.status.success());
    }
    #[cfg(not(target_os = "windows"))]
    {
        Ok(false)
    }
}

#[tauri::command]
fn set_launch_on_startup(enabled: bool) -> Result<bool, String> {
    #[cfg(target_os = "windows")]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x08000000;
        const RUN_KEY: &str = r"HKCU\Software\Microsoft\Windows\CurrentVersion\Run";
        if enabled {
            let exe_path = std::env::current_exe()
                .map_err(|e| format!("Không thể xác định đường dẫn ứng dụng: {}", e))?;
            let quoted = format!("\"{}\"", exe_path.to_string_lossy());
            let output = std::process::Command::new("reg")
                .args(["add", RUN_KEY, "/v", "Spytify", "/t", "REG_SZ", "/d", &quoted, "/f"])
                .creation_flags(CREATE_NO_WINDOW)
                .output()
                .map_err(|e| format!("Không thể ghi Registry Windows: {}", e))?;
            if !output.status.success() {
                let err_msg = String::from_utf8_lossy(&output.stderr);
                return Err(format!("Không thể bật khởi động cùng Windows: {}", err_msg.trim()));
            }
            return Ok(true);
        } else {
            let _ = std::process::Command::new("reg")
                .args(["delete", RUN_KEY, "/v", "Spytify", "/f"])
                .creation_flags(CREATE_NO_WINDOW)
                .output();
            return Ok(false);
        }
    }
    #[cfg(not(target_os = "windows"))]
    {
        let _ = enabled;
        Err("Tính năng khởi động cùng Windows chỉ khả dụng trên hệ điều hành Windows.".to_string())
    }
}

#[tauri::command]
fn clear_app_cache() -> Result<u64, String> {
    let mut cleared: u64 = 0;

    if let Ok(mut guard) = RELATED_CACHE.lock() {
        if let Some(map) = guard.as_mut() {
            cleared += map.len() as u64;
            map.clear();
        }
    }

    let temp_dir = std::env::temp_dir();
    for filename in [
        "Spytify_Update.dmg",
        "Spytify_Update_Setup.exe",
        "Spytify_Update.exe",
    ] {
        let candidate = temp_dir.join(filename);
        if candidate.is_file() && std::fs::remove_file(&candidate).is_ok() {
            cleared += 1;
        }
    }

    cleared += proxy::prune_cover_cache(100, 20 * 1024 * 1024);

    Ok(cleared)
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
#[tauri::command]
async fn probe_audio_duration(path: String) -> Result<f64, String> {
    tokio::task::spawn_blocking(move || -> Result<f64, String> {
        use symphonia::core::formats::FormatOptions;
        use symphonia::core::io::MediaSourceStream;
        use symphonia::core::meta::MetadataOptions;
        use symphonia::core::probe::Hint;

        let file = std::fs::File::open(&path).map_err(|e| e.to_string())?;
        let mss = MediaSourceStream::new(Box::new(file), Default::default());
        let mut hint = Hint::new();
        if let Some(ext) = std::path::Path::new(&path).extension().and_then(|e| e.to_str()) {
            hint.with_extension(ext);
        }
        let probed = symphonia::default::get_probe()
            .format(&hint, mss, &FormatOptions::default(), &MetadataOptions::default())
            .map_err(|e| e.to_string())?;
        let format = probed.format;
        let track = format
            .tracks()
            .iter()
            .find(|t| t.codec_params.codec != symphonia::core::codecs::CODEC_TYPE_NULL)
            .ok_or_else(|| "no audio track".to_string())?;
        let params = track.codec_params.clone();
        let time_base = params.time_base.ok_or_else(|| "no time base".to_string())?;
        let n_frames = params.n_frames.ok_or_else(|| "no duration".to_string())?;
        let t = time_base.calc_time(n_frames);
        Ok(t.seconds as f64 + t.frac)
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn compress_image(data: Vec<u8>, max_size: u32, quality: u8) -> Result<Vec<u8>, String> {
    tokio::task::spawn_blocking(move || -> Result<Vec<u8>, String> {
        use image::ImageFormat;

        let img = image::load_from_memory(&data).map_err(|e| e.to_string())?;
        let resized = if img.width() > max_size || img.height() > max_size {
            img.thumbnail(max_size, max_size)
        } else {
            img
        };
        let is_png = data.starts_with(&[0x89, b'P', b'N', b'G']);
        let mut out = std::io::Cursor::new(Vec::new());
        if is_png {
            resized.write_to(&mut out, ImageFormat::Png).map_err(|e| e.to_string())?;
        } else {
            let rgb = resized.to_rgb8();
            let mut encoder = image::codecs::jpeg::JpegEncoder::new_with_quality(
                &mut out,
                quality.clamp(1, 100),
            );
            encoder.encode_image(&rgb).map_err(|e| e.to_string())?;
        }
        Ok(out.into_inner())
    })
    .await
    .map_err(|e| e.to_string())?
}
fn dedupe_key(title: &str, artist: &str) -> String {
    let clean = |s: &str| -> String {
        s.to_lowercase()
            .replace(|c: char| !c.is_alphanumeric() && !c.is_whitespace(), " ")
            .split_whitespace()
            .collect::<Vec<_>>()
            .join(" ")
    };
    format!("{}|{}", clean(title), clean(artist))
}

/// Rust-native equivalent of `deduplicateTracks` in `trackUtils.ts`.
/// Keeps the first occurrence of every (title, artist) pair and can prefer a
/// downloaded local file over the same song coming from a stream source.
#[tauri::command]
fn dedupe_tracks(tracks: Vec<models::Track>, prefer_local: bool) -> Vec<models::Track> {
    use std::collections::HashMap;

    let mut by_key: HashMap<String, usize> = HashMap::new();
    let mut out: Vec<models::Track> = Vec::with_capacity(tracks.len());
    for track in tracks {
        let key = dedupe_key(&track.title, &track.artist);
        if let Some(&idx) = by_key.get(&key) {
            if prefer_local
                && matches!(track.source, models::TrackSource::Local)
                && !matches!(out[idx].source, models::TrackSource::Local)
            {
                out[idx] = track;
            }
            continue;
        }
        by_key.insert(key, out.len());
        out.push(track);
    }
    out
}
fn normalize_key_part(value: Option<&serde_json::Value>) -> String {
    value
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_lowercase()
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
}

/// Rust equivalent of `dedupeResults` in `weeklyMix.ts`: drop duplicates by
/// (url_or_id) and (title::artist), capped at `limit`.
#[tauri::command]
fn dedupe_search_results(items: Vec<serde_json::Value>, limit: u32) -> Vec<serde_json::Value> {
    use std::collections::HashSet;

    let mut seen_ids: HashSet<String> = HashSet::new();
    let mut seen_titles: HashSet<String> = HashSet::new();
    let mut out: Vec<serde_json::Value> = Vec::with_capacity(items.len().min(limit as usize));

    for item in items {
        if item.get("url_or_id").and_then(|v| v.as_str()).unwrap_or("").is_empty()
            || item.get("title").and_then(|v| v.as_str()).unwrap_or("").is_empty()
        {
            continue;
        }
        let id_key = normalize_key_part(item.get("url_or_id"));
        let title_key = format!(
            "{}::{}",
            normalize_key_part(item.get("title")),
            normalize_key_part(item.get("artist"))
        );
        if seen_ids.contains(&id_key) || seen_titles.contains(&title_key) {
            continue;
        }
        seen_ids.insert(id_key);
        seen_titles.insert(title_key);
        out.push(item);
        if out.len() as u32 >= limit {
            break;
        }
    }
    out
}

/// Rust equivalent of `matchesArtistList` in `weeklyMix.ts`.
#[tauri::command]
fn matches_artist_list(artist_name: String, artist_targets: Vec<String>) -> bool {
    let lower = artist_name.to_lowercase();
    artist_targets.iter().any(|target| {
        let clean = target.to_lowercase().trim().to_string();
        clean.len() >= 2 && (lower.contains(&clean) || clean.contains(&lower))
    })
}
fn json_str(value: &serde_json::Value, key: &str) -> String {
    value.get(key).and_then(|v| v.as_str()).unwrap_or("").to_string()
}

fn normalize_source(value: &serde_json::Value) -> String {
    let raw = value.as_str().unwrap_or("").trim().to_lowercase();
    match raw.as_str() {
        "local" | "youtube" | "soundcloud" | "audius" => raw,
        _ => "youtube".to_string(),
    }
}

fn to_search_result(t: &serde_json::Value, fallback_album: &str) -> serde_json::Value {
    let artist = {
        let a = json_str(t, "artist");
        if a.is_empty() { "Unknown Artist".to_string() } else { a }
    };
    let album = {
        let a = json_str(t, "album");
        if a.is_empty() { fallback_album.to_string() } else { a }
    };
    let url_or_id = {
        let u = json_str(t, "path_or_url");
        if u.is_empty() { json_str(t, "id") } else { u }
    };
    let source = normalize_source(t.get("source").unwrap_or(&serde_json::Value::Null));
    let thumbnail = t.get("cover_art").or_else(|| t.get("thumbnail")).cloned();
    let duration_secs = t.get("duration_secs").and_then(|v| v.as_u64()).unwrap_or(200);

    serde_json::json!({
        "title": json_str(t, "title"),
        "artist": artist,
        "album": album,
        "duration_secs": duration_secs,
        "source": source,
        "url_or_id": url_or_id,
        "thumbnail": thumbnail,
    })
}

fn history_to_search_result(h: &serde_json::Value) -> Option<serde_json::Value> {
    let mut parsed: Option<serde_json::Value> = None;
    if let Some(tj) = h.get("track_json") {
        parsed = if let Some(s) = tj.as_str() {
            serde_json::from_str(s).ok()
        } else {
            Some(tj.clone())
        };
    }
    let url = {
        let mut u = json_str(h, "path_or_url");
        if u.is_empty() { if let Some(p) = &parsed { u = json_str(p, "path_or_url"); } }
        if u.is_empty() { if let Some(p) = &parsed { u = json_str(p, "url_or_id"); } }
        if u.is_empty() { u = json_str(h, "track_id"); }
        u.trim().to_string()
    };
    let title = {
        let mut t = json_str(h, "track_title");
        if t.is_empty() { if let Some(p) = &parsed { t = json_str(p, "title"); } }
        t.trim().to_string()
    };
    if url.is_empty() || title.is_empty() { return None; }

    let artist = {
        let mut a = json_str(h, "artist");
        if a.is_empty() { if let Some(p) = &parsed { a = json_str(p, "artist"); } }
        if a.is_empty() { a = "Unknown Artist".to_string(); }
        a
    };
    let album = {
        let mut a = parsed.as_ref().map(|p| json_str(p, "album")).unwrap_or_default();
        if a.is_empty() { a = "Weekly Replay".to_string(); }
        a
    };
    let thumbnail = parsed.as_ref().and_then(|p| {
        ["thumbnail", "cover_art", "album_art_url"]
            .iter()
            .find_map(|k| p.get(k).and_then(|v| v.as_str()))
            .map(|s| s.to_string())
    }).or_else(|| h.get("cover_art").and_then(|v| v.as_str()).map(|s| s.to_string()));

    Some(serde_json::json!({
        "title": title,
        "artist": artist,
        "album": album,
        "duration_secs": h.get("duration_secs").and_then(|v| v.as_u64()).or_else(|| parsed.as_ref().and_then(|p| p.get("duration_secs").and_then(|v| v.as_u64()))).unwrap_or(200),
        "source": normalize_source(h.get("source").or_else(|| parsed.as_ref().and_then(|p| p.get("source"))).unwrap_or(&serde_json::Value::Null)),
        "url_or_id": url,
        "thumbnail": thumbnail,
    }))
}

fn is_music_only(item: &serde_json::Value) -> bool {
    // Mirrors `isMusicOnlyMixItem` in `src/utils/weeklyMix.ts`: mixes must keep
    // real songs only, excluding live broadcasts, 24/7 radio, podcasts and
    // full-album uploads (the previous inverted check let live streams in and
    // pushed normal tracks out of the native Rust mix plan).
    if json_str(item, "title").is_empty() {
        return false;
    }
    if item.get("is_live").and_then(|v| v.as_bool()) == Some(true) {
        return false;
    }
    let title = json_str(item, "title").to_lowercase();
    let album = json_str(item, "album").to_lowercase();
    let marker = format!("{} {}", title, album);
    const MARKERS: [&str; 10] = [
        "live stream",
        "livestream",
        "trực tiếp",
        "24/7",
        "lofi hip hop radio",
        "live radio",
        "radio 📚",
        "podcast",
        "full album",
        "full soundtrack",
    ];
    if MARKERS.iter().any(|m| marker.contains(m)) {
        return false;
    }

    // Same live-broadcast heuristics as `isTrackLiveBroadcast` for YouTube
    // items that don't carry an explicit `is_live` flag.
    let source = {
        let raw = json_str(item, "source").to_lowercase();
        if raw.is_empty() { "youtube".to_string() } else { raw }
    };
    if source == "youtube" && item.get("is_live").and_then(|v| v.as_bool()).is_none() {
        if json_str(item, "album") == "On-Demand Music Queue" {
            return true;
        }
        const RECORDED_LIVE_KEYWORDS: [&str; 8] = [
            "live lounge",
            "live session",
            "live at",
            "live in",
            "live acoustic",
            "live version",
            "live performance",
            "live cover",
        ];
        if RECORDED_LIVE_KEYWORDS.iter().any(|k| title.contains(k)) {
            return true;
        }
        let duration = item.get("duration_secs").and_then(|v| v.as_u64()).unwrap_or(0);
        if duration == 0 {
            return false;
        }
        if [
            "24/7",
            "trực tiếp",
            "livestream",
            "live stream",
            "live radio",
            "hip hop radio",
            "lofi radio",
            "chill radio",
        ]
        .iter()
        .any(|k| title.contains(k))
        {
            return false;
        }
        if (title.contains("radio") || title.contains("live")) && duration > 7200 {
            return false;
        }
    }
    true
}

fn is_music_key(title: &str, artist: &str) -> String {
    let clean = |s: &str| s.to_lowercase().split_whitespace().collect::<Vec<_>>().join(" ");
    format!("{}::{}", clean(title), clean(artist))
}

fn contains_any(haystack: &str, needles: &[&str]) -> bool {
    needles.iter().any(|kw| haystack.contains(kw))
}

/// Port of `buildMixPools` from `weeklyMix.ts` (pure filtering/ranking pool).
#[tauri::command]
fn build_mix_pools(
    history: Vec<serde_json::Value>,
    favorites: Vec<serde_json::Value>,
    curated_by_category: serde_json::Value,
    recent_artists: Vec<serde_json::Value>,
) -> serde_json::Value {
    use std::collections::{HashMap, HashSet};

    let fav_results: Vec<serde_json::Value> = favorites
        .iter()
        .map(|t| to_search_result(t, "Weekly Mix"))
        .filter(|r| is_music_only(r))
        .collect();

    let mut history_results: Vec<serde_json::Value> = Vec::new();
    let mut play_freq: HashMap<String, (serde_json::Value, u32)> = HashMap::new();
    for raw in &history {
        if let Some(item) = history_to_search_result(raw) {
            if !is_music_only(&item) { continue; }
            let key = is_music_key(
                item.get("title").and_then(|v| v.as_str()).unwrap_or(""),
                item.get("artist").and_then(|v| v.as_str()).unwrap_or(""),
            );
            match play_freq.get_mut(&key) {
                Some(entry) => {
                    entry.1 += 1;
                    if entry.0.get("thumbnail").and_then(|v| v.as_str()).is_none() {
                        if let Some(thumb) = item.get("thumbnail").and_then(|v| v.as_str()) {
                            entry.0["thumbnail"] = serde_json::Value::String(thumb.to_string());
                        }
                    }
                }
                None => { play_freq.insert(key, (item.clone(), 1)); }
            }
            history_results.push(item);
        }
    }

    let mut known_ids: HashSet<String> = HashSet::new();
    let mut known_titles: HashSet<String> = HashSet::new();
    for item in fav_results.iter().chain(history_results.iter()) {
        if let Some(v) = item.get("url_or_id").and_then(|v| v.as_str()) {
            if !v.is_empty() { known_ids.insert(v.to_lowercase()); }
        }
        let t = is_music_key(
            item.get("title").and_then(|v| v.as_str()).unwrap_or(""),
            item.get("artist").and_then(|v| v.as_str()).unwrap_or(""),
        );
        if !t.ends_with("::") { known_titles.insert(t); }
    }

    let flat_curated: Vec<serde_json::Value> = curated_by_category
        .as_object()
        .map(|obj| obj.values().flat_map(|arr| arr.as_array().cloned().unwrap_or_default()).collect::<Vec<serde_json::Value>>())
        .unwrap_or_default()
        .into_iter()
        .filter(|r| is_music_only(r))
        .collect();
    let all_curated = {
        let mut v = flat_curated.clone();
        v.truncate(140);
        v
    };

    let top_artists: Vec<String> = recent_artists.iter().take(8).map(|a| json_str(a, "artist")).filter(|s| !s.is_empty()).collect();
    let taste_curated: Vec<serde_json::Value> = all_curated.iter().filter(|t| {
        let artist = json_str(t, "artist").to_lowercase();
        top_artists.iter().any(|n| { let c = n.to_lowercase(); c.len() >= 2 && (artist.contains(&c) || c.contains(&artist)) })
    }).cloned().collect();

    let fresh: Vec<serde_json::Value> = all_curated.iter().filter(|t| {
        let id = json_str(t, "url_or_id").to_lowercase();
        let tk = is_music_key(
            t.get("title").and_then(|v| v.as_str()).unwrap_or(""),
            t.get("artist").and_then(|v| v.as_str()).unwrap_or(""),
        );
        !known_ids.contains(&id) && !known_titles.contains(&tk)
    }).cloned().collect();
    let discovery = if fresh.len() >= 6 { fresh.clone() } else { all_curated.clone() };

    let mut freq_vec: Vec<(serde_json::Value, u32)> = play_freq.into_values().collect();
    freq_vec.sort_by(|a, b| b.1.cmp(&a.1));
    let replay_ranked: Vec<serde_json::Value> = freq_vec.into_iter().map(|(item, _)| item).collect();

    const CHILL_CATS: [&str; 5] = ["cortisol", "lofi", "working", "acoustic", "nightdrive"];
    const ENERGY_CATS: [&str; 6] = ["nightdrive", "gym", "lockin", "edm", "hiphop", "phonk"];
    const CHILL_KW: [&str; 13] = ["lofi", "lo-fi", "chill", "acoustic", "piano", "ambient", "sleep", "study", "focus", "rain", "ballad", "jazz", "cortisol"];
    const ENERGY_KW: [&str; 13] = ["remix", "phonk", "edm", "trap", "drill", "gym", "workout", "drive", "night", "club", "house", "rock", "rap"];

    let cat = curated_by_category.as_object();
    let chill_curated: Vec<serde_json::Value> = CHILL_CATS.iter().flat_map(|c| cat.and_then(|o| o.get(*c)).and_then(|v| v.as_array()).cloned().unwrap_or_default()).filter(|r| is_music_only(r)).take(60).collect();
    let energy_curated: Vec<serde_json::Value> = ENERGY_CATS.iter().flat_map(|c| cat.and_then(|o| o.get(*c)).and_then(|v| v.as_array()).cloned().unwrap_or_default()).filter(|r| is_music_only(r)).take(60).collect();
    let chill_user: Vec<serde_json::Value> = fav_results.iter().chain(history_results.iter()).filter(|t| {
        let combined = format!("{} {} {}", json_str(t, "title"), json_str(t, "artist"), json_str(t, "album")).to_lowercase();
        contains_any(&combined, &CHILL_KW)
    }).cloned().collect();
    let energy_user: Vec<serde_json::Value> = fav_results.iter().chain(history_results.iter()).filter(|t| {
        let combined = format!("{} {} {}", json_str(t, "title"), json_str(t, "artist"), json_str(t, "album")).to_lowercase();
        contains_any(&combined, &ENERGY_KW)
    }).cloned().collect();

    serde_json::json!({
        "favResults": fav_results,
        "historyResults": history_results,
        "allCuratedPool": all_curated,
        "topArtistNames": top_artists,
        "tasteCurated": taste_curated,
        "discoverySource": discovery,
        "replayRanked": replay_ranked,
        "chillCuratedPool": chill_curated,
        "chillUserPool": chill_user,
        "energyCuratedPool": energy_curated,
        "energyUserPool": energy_user,
        "artistHighlight": top_artists.iter().take(2).cloned().collect::<Vec<_>>().join(" & "),
    })
}
/// Full image pipeline in Rust: decode -> crop -> resize -> encode JPEG.
/// JS keeps the interactive crop UI (x/y/w/h) and ships only the raw bytes.
#[tauri::command]
async fn process_image(
    data: Vec<u8>,
    x: u32,
    y: u32,
    w: u32,
    h: u32,
    out_size: u32,
    quality: u8,
) -> Result<Vec<u8>, String> {
    tokio::task::spawn_blocking(move || -> Result<Vec<u8>, String> {
        let img = image::load_from_memory(&data).map_err(|e| e.to_string())?;
        let (iw, ih) = (img.width(), img.height());
        let w = w.min(iw.saturating_sub(x)).max(1);
        let h = h.min(ih.saturating_sub(y)).max(1);
        let cropped = img.crop_imm(x, y, w, h);
        let resized = if cropped.width() > out_size || cropped.height() > out_size {
            cropped.thumbnail(out_size, out_size)
        } else {
            cropped
        };
        let rgb = resized.to_rgb8();
        let mut out = std::io::Cursor::new(Vec::new());
        let mut encoder = image::codecs::jpeg::JpegEncoder::new_with_quality(
            &mut out,
            quality.clamp(1, 100),
        );
        encoder.encode_image(&rgb).map_err(|e| e.to_string())?;
        Ok(out.into_inner())
    })
    .await
    .map_err(|e| e.to_string())?
}
fn jstr(value: &serde_json::Value, key: &str) -> String {
    value.get(key).and_then(|v| v.as_str()).unwrap_or("").to_string()
}

fn ju64(value: &serde_json::Value, key: &str) -> u64 {
    value.get(key).and_then(|v| v.as_u64()).unwrap_or(0)
}

/// Scoring loop of `pickBestYoutubeMatchForImportedTrack` (playlist import).
/// Token normalisation stays in JS (cheap); the O(n·tokens) scoring runs here.
#[tauri::command]
fn pick_best_youtube_match(
    target_title_lower: String,
    title_tokens: Vec<String>,
    artist_tokens: Vec<String>,
    target_duration_secs: u64,
    candidates: Vec<serde_json::Value>,
) -> Option<serde_json::Value> {
    const UNWANTED: [&str; 9] = [
        "karaoke", "nightcore", "8d", "slowed", "reverb", "cover", "reaction", "tutorial", "piano",
    ];
    if candidates.is_empty() {
        return None;
    }
    let target_title_lower = target_title_lower.to_lowercase();
    let mut best: Option<serde_json::Value> = None;
    let mut best_score: i64 = i64::MIN;

    for cand in &candidates {
        if jstr(cand, "source") != "youtube" || jstr(cand, "url_or_id").is_empty() {
            continue;
        }
        let cand_title_lower = jstr(cand, "title").to_lowercase();
        let cand_artist_lower = jstr(cand, "artist").to_lowercase();
        let cand_combined = format!("{} {}", cand_title_lower, cand_artist_lower);
        let mut score: i64 = 0;

        if !title_tokens.is_empty() {
            let matched = title_tokens
                .iter()
                .filter(|tok| cand_title_lower.contains(tok.as_str()))
                .count();
            score += ((matched as f64 / title_tokens.len() as f64) * 60.0).round() as i64;
        }

        for tok in &artist_tokens {
            if cand_combined.contains(tok.as_str()) {
                score += 15;
            }
        }

        if cand_title_lower.contains("official audio")
            || cand_title_lower.contains("official video")
            || cand_artist_lower.contains("topic")
            || cand_title_lower.contains("lyrics")
        {
            score += 10;
        }

        for bad in UNWANTED {
            if cand_title_lower.contains(bad) && !target_title_lower.contains(bad) {
                score -= 45;
            }
        }

        let cand_duration = ju64(cand, "duration_secs");
        if target_duration_secs > 0 && cand_duration > 0 {
            let diff = target_duration_secs.abs_diff(cand_duration);
            if diff <= 12 {
                score += 25;
            } else if diff <= 25 {
                score += 12;
            } else if diff > 90 {
                score -= 35;
            }
        }

        if score > best_score {
            best_score = score;
            best = Some(cand.clone());
        }
    }

    best.or_else(|| candidates.first().cloned())
}
fn has_cjk(s: &str) -> bool {
    s.chars().any(|c| {
        let u = c as u32;
        (0x3040..=0x30ff).contains(&u)
            || (0x3400..=0x9fff).contains(&u)
            || (0xac00..=0xd7af).contains(&u)
    })
}

fn clean_query_term(text: &str) -> String {
    // Remove bracketed info, common noise words, and non-alphanumerics.
    let mut out = String::with_capacity(text.len());
    let mut depth: i32 = 0;
    for ch in text.chars() {
        match ch {
            '(' | '[' => { depth += 1; out.push(' '); }
            ')' | ']' => { depth = (depth - 1).max(0); out.push(' '); }
            _ => {
                if depth == 0 {
                    if ch.is_alphanumeric() || ch.is_whitespace() { out.push(ch); } else { out.push(' '); }
                }
            }
        }
    }
    let noise = [
        "feat", "ft", "cùng với", "với", "official music video", "official video", "mv", "audio",
        "lyric", "lyrics",
    ];
    let mut cleaned = out.to_lowercase();
    for n in noise {
        cleaned = cleaned.replace(n, " ");
    }
    cleaned.split_whitespace().collect::<Vec<_>>().join(" ")
}

fn tokenize_match(s: &str) -> Vec<String> {
    let mut tokens: Vec<String> = Vec::new();
    let mut cur = String::new();
    for ch in s.chars() {
        if ch.is_alphanumeric() {
            cur.push(ch);
        } else if !cur.is_empty() {
            tokens.push(cur.to_lowercase());
            cur.clear();
        }
    }
    if !cur.is_empty() { tokens.push(cur.to_lowercase()); }
    tokens
}

/// Port of `isSongRelevantMatch` (sevenCloudsResolver) as a batch filter:
/// returns the subset of candidates that genuinely match the target song.
#[tauri::command]
fn filter_relevant_candidates(
    candidates: Vec<serde_json::Value>,
    target_title: String,
    target_artist: String,
) -> Vec<serde_json::Value> {
    if target_title.is_empty() { return Vec::new(); }
    let target_title_lower = target_title.to_lowercase();
    let unwanted = ["nightcore", "slowed", "8d", "karaoke", "instrumental", "cover", "reaction", "parody"];
    let generic_artists = ["youtube", "unknown", "unknown artist", "various artists", "topic", "soundcloud", "audius"];

    let cleaned_t = clean_query_term(&target_title);
    let mut t_words: Vec<String> = tokenize_match(&cleaned_t)
        .into_iter()
        .filter(|w| w.chars().count() >= 2 || has_cjk(w))
        .collect();
    if t_words.is_empty() {
        t_words = tokenize_match(&target_title);
    }
    if t_words.is_empty() { return Vec::new(); }

    let raw_artist_lower = target_artist.trim().to_lowercase();
    let a_words: Vec<String> = if raw_artist_lower.is_empty() || generic_artists.contains(&raw_artist_lower.as_str()) {
        Vec::new()
    } else {
        tokenize_match(&clean_query_term(&target_artist))
            .into_iter()
            .filter(|w| w.chars().count() >= 2 || has_cjk(w))
            .collect()
    };

    let mut out = Vec::new();
    for cand in candidates {
        let c_title_lower = jstr(&cand, "title").to_lowercase();
        let c_author_lower = jstr(&cand, "author").to_lowercase();

        if unwanted.iter().any(|tag| c_title_lower.contains(tag) && !target_title_lower.contains(tag)) {
            continue;
        }

        let c_title_tokens: std::collections::HashSet<String> =
            tokenize_match(&jstr(&cand, "title")).into_iter().collect();
        let matched_title = t_words.iter().filter(|w| {
            if has_cjk(w) { c_title_lower.contains(w.as_str()) } else { c_title_tokens.contains(*w) }
        }).count();
        let required = if t_words.len() <= 2 { t_words.len() } else { (t_words.len() as f64 * 0.65).ceil() as usize };
        if matched_title < required { continue; }

        if !a_words.is_empty() {
            let c_all_lower = format!("{} {}", c_title_lower, c_author_lower);
            let mut c_all_tokens: std::collections::HashSet<String> = c_title_tokens.clone();
            c_all_tokens.extend(tokenize_match(&jstr(&cand, "author")));
            let matched_artist = a_words.iter().any(|w| {
                if has_cjk(w) { c_all_lower.contains(w.as_str()) } else { c_all_tokens.contains(w) }
            });
            if !matched_artist { continue; }
        }

        out.push(cand);
    }
    out
}
fn message_sort_key(msg: &serde_json::Value) -> (String, i64, String) {
    let created = msg.get("created_at").and_then(|v| v.as_str()).unwrap_or("").to_string();
    let id = msg.get("id").and_then(|v| v.as_str()).unwrap_or("").to_string();
    let id_ts = id
        .chars()
        .collect::<String>()
        .split(|c: char| !c.is_ascii_digit())
        .filter(|part| part.len() == 13)
        .filter_map(|part| part.parse::<i64>().ok())
        .next()
        .unwrap_or(0);
    (created, id_ts, id)
}

/// Chronological message ordering for the Spy Jam chat (mirrors
/// `sortMessagesChronologically` in `CommunityMessageUtils.ts`).
#[tauri::command]
fn sort_messages(mut messages: Vec<serde_json::Value>) -> Vec<serde_json::Value> {
    messages.sort_by(|a, b| message_sort_key(a).cmp(&message_sort_key(b)));
    messages
}

/// Merge two message lists, de-duplicating by `id` and keeping the newest
/// payload for duplicated ids, then sorting chronologically.
#[tauri::command]
fn merge_messages(
    existing: Vec<serde_json::Value>,
    incoming: Vec<serde_json::Value>,
) -> Vec<serde_json::Value> {
    use std::collections::HashMap;

    let mut index: HashMap<String, usize> = HashMap::new();
    let mut merged: Vec<serde_json::Value> = Vec::with_capacity(existing.len() + incoming.len());

    for msg in existing.into_iter().chain(incoming.into_iter()) {
        let id = msg.get("id").and_then(|v| v.as_str()).unwrap_or("").to_string();
        if id.is_empty() {
            merged.push(msg);
            continue;
        }
        match index.get(&id) {
            Some(&pos) => { merged[pos] = msg; }
            None => {
                index.insert(id, merged.len());
                merged.push(msg);
            }
        }
    }

    merged.sort_by(|a, b| message_sort_key(a).cmp(&message_sort_key(b)));
    merged
}
/// Builds the Home "artist preview" map (artist -> up to `limit` distinct
/// sanitized track titles) from play history, mirroring `artistTrackPreviews`.
#[tauri::command]
fn build_artist_previews(
    history: Vec<serde_json::Value>,
    limit: u32,
) -> serde_json::Value {
    use serde_json::Map;

    fn sanitize(raw: &str) -> String {
        let mut out = String::with_capacity(raw.len());
        let mut depth = 0i32;
        for ch in raw.chars() {
            match ch {
                '(' | '[' => { depth += 1; }
                ')' | ']' => { depth = (depth - 1).max(0); }
                _ if depth == 0 => out.push(ch),
                _ => {}
            }
        }
        let cleaned = out
            .replace("(Official", " ")
            .replace("[Official", " ");
        cleaned.split_whitespace().collect::<Vec<_>>().join(" ")
    }

    let mut map: Map<String, serde_json::Value> = Map::new();
    for item in &history {
        let artist = item.get("artist").and_then(|v| v.as_str()).unwrap_or("").trim().to_lowercase();
        if artist.is_empty() { continue; }
        let title = sanitize(item.get("title").and_then(|v| v.as_str()).unwrap_or("")).trim().to_string();
        if title.is_empty() { continue; }
        let entry = map.entry(artist).or_insert_with(|| serde_json::Value::Array(Vec::new()));
        if let serde_json::Value::Array(list) = entry {
            let exists = list.iter().any(|t| {
                t.as_str().map(|s| s.to_lowercase() == title.to_lowercase()).unwrap_or(false)
            });
            if !exists && (list.len() as u32) < limit {
                list.push(serde_json::Value::String(title));
            }
        }
    }
    serde_json::Value::Object(map)
}
fn hash_seed_fnv1a(input: &str) -> u32 {
    let mut h: u32 = 2166136261;
    for b in input.bytes() {
        h ^= b as u32;
        h = h.wrapping_mul(16777619);
    }
    h
}

/// Deterministic Fisher–Yates shuffle with the same FNV-1a seed + LCG as
/// `seededShuffle` in `weeklyMix.ts` (so mix ordering stays identical).
#[tauri::command]
fn seeded_shuffle(items: Vec<serde_json::Value>, seed: String) -> Vec<serde_json::Value> {
    let mut arr = items;
    let hashed = hash_seed_fnv1a(&seed);
    let mut state = if hashed == 0 { 1 } else { hashed };
    if arr.len() > 1 {
        for i in (1..arr.len()).rev() {
            state = state.wrapping_mul(1664525).wrapping_add(1013904223);
            let j = (state % (i as u32 + 1)) as usize;
            arr.swap(i, j);
        }
    }
    arr
}
/// Splits Spy Jam members into bots / online humans / offline humans, mirroring
/// the grouping logic used by the CommunityView member list.
#[tauri::command]
fn split_member_sections(
    members: Vec<serde_json::Value>,
    active_bot_ids: Vec<String>,
    demand_bot_ids: Vec<String>,
) -> serde_json::Value {
    const FIXED_BOT_IDS: [&str; 3] = ["usr_host", "usr_agent_01", "usr_luna_lofi"];
    let is_bot = |member: &serde_json::Value| -> bool {
        let id = member.get("id").and_then(|v| v.as_str()).unwrap_or("");
        let is_host = member.get("isHost").and_then(|v| v.as_bool()).unwrap_or(false);
        active_bot_ids.iter().any(|b| b == id)
            || is_host
            || FIXED_BOT_IDS.contains(&id)
            || id == "usr_music_bot"
            || id.starts_with("usr_music_bot")
            || demand_bot_ids.iter().any(|b| b == id)
    };

    let mut bots = Vec::new();
    let mut online = Vec::new();
    let mut offline = Vec::new();
    for member in members {
        if is_bot(&member) {
            bots.push(member);
            continue;
        }
        let status = member.get("status").and_then(|v| v.as_str()).unwrap_or("");
        if status == "online" || status == "dnd" {
            online.push(member);
        } else if status == "offline" {
            offline.push(member);
        }
    }
    serde_json::json!({ "bots": bots, "online": online, "offline": offline })
}
// ---------------------------------------------------------------------------
// Read-state (unread watermark) helpers — ported from services/readStateSync.ts
// ---------------------------------------------------------------------------

fn days_from_civil(y: i64, m: i64, d: i64) -> i64 {
    let y = if m <= 2 { y - 1 } else { y };
    let era = if y >= 0 { y } else { y - 399 } / 400;
    let yoe = y - era * 400;
    let mp = if m > 2 { m - 3 } else { m + 9 };
    let doy = (153 * mp + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146097 + doe - 719468
}

fn civil_from_days(z: i64) -> (i64, i64, i64) {
    let z = z + 719468;
    let era = if z >= 0 { z } else { z - 146096 } / 146097;
    let doe = z - era * 146097;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    let y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    (if m <= 2 { y + 1 } else { y }, m, d)
}

fn format_iso_ms(ms: i64) -> String {
    if ms <= 0 {
        return String::new();
    }
    let secs = ms / 1000;
    let milli = ms % 1000;
    let days = secs.div_euclid(86_400);
    let rem = secs.rem_euclid(86_400);
    let (y, m, d) = civil_from_days(days);
    let hh = rem / 3600;
    let mm = (rem % 3600) / 60;
    let ss = rem % 60;
    format!(
        "{:04}-{:02}-{:02}T{:02}:{:02}:{:02}.{:03}Z",
        y, m, d, hh, mm, ss, milli
    )
}

fn parse_epoch_ms(value: Option<&str>) -> i64 {
    let raw = match value {
        Some(v) => v.trim(),
        None => return 0,
    };
    if raw.is_empty() {
        return 0;
    }
    if raw.len() >= 10 && raw.chars().all(|c| c.is_ascii_digit()) {
        let num: i64 = raw.parse().unwrap_or(0);
        if num <= 0 {
            return 0;
        }
        return if raw.len() == 10 { num * 1000 } else { num };
    }
    // Minimal ISO-8601 parser: YYYY-MM-DDTHH:MM:SS(.fff)?Z
    let (date_part, time_part) = match raw.split_once('T') {
        Some(parts) => parts,
        None => return 0,
    };
    let date_nums: Vec<i64> = date_part
        .split('-')
        .filter_map(|p| p.parse::<i64>().ok())
        .collect();
    if date_nums.len() != 3 {
        return 0;
    }
    let time_clean = time_part.trim_end_matches('Z');
    let (clock, frac) = match time_clean.split_once('.') {
        Some((c, f)) => (c, f),
        None => (time_clean, ""),
    };
    let clock_nums: Vec<i64> = clock
        .split(':')
        .filter_map(|p| p.parse::<i64>().ok())
        .collect();
    if clock_nums.len() < 2 {
        return 0;
    }
    let hh = clock_nums[0];
    let mm = clock_nums[1];
    let ss = *clock_nums.get(2).unwrap_or(&0);
    let milli = if frac.is_empty() {
        0
    } else {
        let digits: String = frac.chars().take(3).collect();
        let padded = format!("{:0<3}", digits);
        padded.parse::<i64>().unwrap_or(0)
    };
    let days = days_from_civil(date_nums[0], date_nums[1], date_nums[2]);
    let total_secs = days * 86_400 + hh * 3600 + mm * 60 + ss;
    total_secs * 1000 + milli
}

fn as_timestamp_map(value: Option<&serde_json::Value>) -> std::collections::BTreeMap<String, i64> {
    let mut out = std::collections::BTreeMap::new();
    if let Some(serde_json::Value::Object(map)) = value {
        for (key, val) in map {
            if key.is_empty() {
                continue;
            }
            let ms = parse_epoch_ms(val.as_str());
            if ms > 0 {
                out.insert(key.clone(), ms);
            }
        }
    }
    out
}

fn merge_timestamp_maps(
    local: &std::collections::BTreeMap<String, i64>,
    remote: &std::collections::BTreeMap<String, i64>,
) -> serde_json::Value {
    let mut merged = serde_json::Map::new();
    let mut keys: std::collections::BTreeSet<&String> = local.keys().collect();
    keys.extend(remote.keys());
    for key in keys {
        let winner = local.get(key).copied().unwrap_or(0).max(remote.get(key).copied().unwrap_or(0));
        if winner > 0 {
            merged.insert(key.clone(), serde_json::Value::String(format_iso_ms(winner)));
        }
    }
    serde_json::Value::Object(merged)
}

/// Monotonic merge of local + remote read-state watermarks (never regresses).
#[tauri::command]
fn merge_read_states(local: serde_json::Value, remote: serde_json::Value) -> serde_json::Value {
    let local_dm = as_timestamp_map(local.get("dmReadAt"));
    let remote_dm = as_timestamp_map(remote.get("dmReadAt"));
    let local_ch = as_timestamp_map(local.get("channelReadAt"));
    let remote_ch = as_timestamp_map(remote.get("channelReadAt"));
    let local_updated = parse_epoch_ms(local.get("updatedAt").and_then(|v| v.as_str()));
    let remote_updated = parse_epoch_ms(remote.get("updatedAt").and_then(|v| v.as_str()));
    let best_updated = local_updated.max(remote_updated);
    serde_json::json!({
        "dmReadAt": merge_timestamp_maps(&local_dm, &remote_dm),
        "channelReadAt": merge_timestamp_maps(&local_ch, &remote_ch),
        "updatedAt": format_iso_ms(best_updated),
    })
}

/// Keys whose read watermark strictly advanced from `prev` to `next`.
#[tauri::command]
fn find_advanced_read_targets(prev_map: serde_json::Value, next_map: serde_json::Value) -> Vec<String> {
    let prev = as_timestamp_map(Some(&prev_map));
    let next = as_timestamp_map(Some(&next_map));
    let mut advanced = Vec::new();
    for (key, next_ms) in &next {
        let prev_ms = prev.get(key).copied().unwrap_or(0);
        if *next_ms > prev_ms {
            advanced.push(key.clone());
        }
    }
    advanced
}
/// Port of `computeSpytifyRecap` (utils/recapStats.ts). `timezone_offset_minutes`
/// matches JS `Date.prototype.getTimezoneOffset()` so "peak hour" stays local.
#[tauri::command]
fn compute_recap(
    history: Vec<serde_json::Value>,
    total_played: i64,
    stats_top_artist: Option<String>,
    favorite_count: i64,
    favorites_count: i64,
    albums_count: i64,
    year: Option<i64>,
    timezone_offset_minutes: i64,
) -> serde_json::Value {
    use serde_json::Map;
    use std::collections::HashMap;

    let year = year.unwrap_or_else(|| {
        let ms = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_millis() as i64)
            .unwrap_or(0);
        let days = ms.div_euclid(86_400_000);
        civil_from_days(days).0
    });

    let mut artist_plays: HashMap<String, (String, i64)> = HashMap::new();
    let mut artist_order: Vec<String> = Vec::new();
    let mut track_map: HashMap<String, serde_json::Value> = HashMap::new();
    let mut track_order: Vec<String> = Vec::new();
    let mut hour_counts = [0i64; 24];
    let mut sampled_secs: i64 = 0;
    let mut sampled_with_duration: i64 = 0;
    let tz_offset_ms = timezone_offset_minutes * 60_000;

    for item in &history {
        let meta = item
            .get("track_json")
            .and_then(|v| v.as_str())
            .and_then(|raw| serde_json::from_str::<serde_json::Value>(raw).ok());
        let meta_get = |key: &str| meta.as_ref().and_then(|m| m.get(key));
        let title = item
            .get("track_title")
            .and_then(|v| v.as_str())
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
            .or_else(|| meta_get("title").and_then(|v| v.as_str()).map(|s| s.trim().to_string()))
            .unwrap_or_else(|| "Unknown Track".to_string());
        let artist = item
            .get("artist")
            .and_then(|v| v.as_str())
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
            .or_else(|| meta_get("artist").and_then(|v| v.as_str()).map(|s| s.trim().to_string()))
            .unwrap_or_else(|| "Unknown Artist".to_string());
        let thumbnail = item
            .get("cover_art")
            .and_then(|v| v.as_str())
            .map(|s| s.to_string())
            .or_else(|| meta_get("cover_art").and_then(|v| v.as_str()).map(|s| s.to_string()));
        let raw_duration = item
            .get("duration_secs")
            .and_then(|v| v.as_f64())
            .or_else(|| meta_get("duration_secs").and_then(|v| v.as_f64()));
        let duration_secs = raw_duration.filter(|d| *d > 0.0 && *d < 7200.0);
        if let Some(d) = duration_secs {
            sampled_secs += d as i64;
            sampled_with_duration += 1;
        }

        let artist_lower = artist.to_lowercase();
        if !artist.is_empty() && artist_lower != "unknown" && artist_lower != "unknown artist" {
            if let Some(entry) = artist_plays.get_mut(&artist_lower) {
                entry.1 += 1;
            } else {
                artist_plays.insert(artist_lower.clone(), (artist.clone(), 1));
                artist_order.push(artist_lower.clone());
            }
        }

        let track_id = item.get("track_id").and_then(|v| v.as_str()).unwrap_or("");
        let track_key = if !track_id.is_empty() {
            track_id.to_string()
        } else {
            format!("{}__{}", title.to_lowercase(), artist.to_lowercase())
        };
        if let Some(existing) = track_map.get_mut(&track_key) {
            let plays = existing.get("plays").and_then(|v| v.as_i64()).unwrap_or(1);
            if let serde_json::Value::Object(obj) = existing {
                obj.insert("plays".to_string(), serde_json::json!(plays + 1));
                let has_thumb = obj.get("thumbnail").map(|v| !v.is_null()).unwrap_or(false);
                if !has_thumb {
                    if let Some(thumb) = thumbnail.clone() {
                        obj.insert("thumbnail".to_string(), serde_json::json!(thumb));
                    }
                }
            }
        } else {
            track_map.insert(
                track_key.clone(),
                serde_json::json!({
                    "id": if track_id.is_empty() { track_key.clone() } else { track_id.to_string() },
                    "title": title.clone(),
                    "artist": artist.clone(),
                    "thumbnail": thumbnail.clone(),
                    "plays": 1,
                }),
            );
            track_order.push(track_key.clone());
        }

        if let Some(listened) = item.get("listened_at").and_then(|v| v.as_str()) {
            let ms = parse_epoch_ms(Some(listened));
            if ms > 0 {
                let local_ms = ms - tz_offset_ms;
                let secs = local_ms.div_euclid(1000);
                let hour = secs.rem_euclid(86_400) / 3600;
                if (0..24).contains(&hour) {
                    hour_counts[hour as usize] += 1;
                }
            }
        }
    }

    let total_plays = total_played.max(history.len() as i64);

    if artist_plays.is_empty() {
        if let Some(top) = stats_top_artist.as_deref() {
            let clean = top.trim();
            if !clean.is_empty() && clean.to_lowercase() != "unknown" {
                artist_plays.insert(clean.to_lowercase(), (clean.to_string(), total_plays.max(1)));
                artist_order.push(clean.to_lowercase());
            }
        }
    }

    let mut sorted_artists: Vec<(String, i64)> = artist_order
        .iter()
        .filter_map(|key| artist_plays.get(key).map(|(_, plays)| (key.clone(), *plays)))
        .collect();
    sorted_artists.sort_by(|a, b| b.1.cmp(&a.1));
    sorted_artists.truncate(5);
    let max_artist_plays = sorted_artists.first().map(|a| a.1).unwrap_or(1).max(1);
    let top_artists: Vec<serde_json::Value> = sorted_artists
        .iter()
        .map(|(key, plays)| {
            let name = artist_plays
                .get(key)
                .map(|(n, _)| n.clone())
                .unwrap_or_else(|| key.clone());
            let percent = ((*plays as f64 / max_artist_plays as f64) * 100.0).round() as i64;
            serde_json::json!({ "name": name, "plays": plays, "percent": percent.max(18) })
        })
        .collect();

    let mut sorted_tracks: Vec<serde_json::Value> = track_order
        .iter()
        .filter_map(|key| track_map.get(key).cloned())
        .collect();
    sorted_tracks.sort_by(|a, b| {
        let av = a.get("plays").and_then(|v| v.as_i64()).unwrap_or(0);
        let bv = b.get("plays").and_then(|v| v.as_i64()).unwrap_or(0);
        bv.cmp(&av)
    });
    sorted_tracks.truncate(5);

    let avg_track_secs = if sampled_with_duration > 0 {
        sampled_secs as f64 / sampled_with_duration as f64
    } else {
        215.0
    };
    let estimated_minutes = ((total_plays as f64 * avg_track_secs) / 60.0).round() as i64;
    let estimated_hours = ((estimated_minutes as f64 / 60.0) * 10.0).round() / 10.0;

    let mut peak_hour: i64 = 21;
    let mut max_hour_count: i64 = 0;
    for (h, count) in hour_counts.iter().enumerate() {
        if *count > max_hour_count {
            max_hour_count = *count;
            peak_hour = h as i64;
        }
    }

    let mut vibe_key = "all_day_explorer";
    if max_hour_count > 0 {
        if !(5..22).contains(&peak_hour) {
            vibe_key = "night_owl";
        } else if (5..12).contains(&peak_hour) {
            vibe_key = "early_bird";
        } else if (12..18).contains(&peak_hour) {
            vibe_key = "afternoon_groover";
        }
    }

    let _ = Map::new();
    serde_json::json!({
        "year": year,
        "totalPlays": total_plays,
        "estimatedMinutes": estimated_minutes,
        "estimatedHours": estimated_hours,
        "favoritesCount": favorites_count.max(favorite_count).max(0),
        "albumsCount": albums_count.max(0),
        "topArtists": top_artists,
        "topTracks": sorted_tracks,
        "peakHour": peak_hour,
        "vibeKey": vibe_key,
    })
}
/// Compacts the localStorage message cache: keeps at most `per_server_limit`
/// newest messages per server and strips heavy inline data: URLs, mirroring
/// `persistServerMessagesCache` in the community hooks.
#[tauri::command]
fn compact_message_cache(
    messages: Vec<serde_json::Value>,
    per_server_limit: u32,
) -> Vec<serde_json::Value> {
    fn is_heavy_data_url(value: Option<&serde_json::Value>) -> bool {
        match value.and_then(|v| v.as_str()) {
            Some(s) => s.starts_with("data:") && s.len() > 4096,
            None => false,
        }
    }

    let mut per_server_count: std::collections::HashMap<String, u32> = std::collections::HashMap::new();
    let mut compact: Vec<serde_json::Value> = Vec::new();
    for message in messages.iter().rev() {
        let key = message
            .get("server_id")
            .and_then(|v| v.as_str())
            .unwrap_or("srv_unknown")
            .to_string();
        let count = per_server_count.entry(key).or_insert(0);
        if *count >= per_server_limit {
            continue;
        }
        *count += 1;

        let mut clone = message.clone();
        if let serde_json::Value::Object(obj) = &mut clone {
            if is_heavy_data_url(obj.get("image_url")) {
                obj.insert("image_url".to_string(), serde_json::Value::Null);
            }
            if is_heavy_data_url(obj.get("avatar")) {
                obj.insert("avatar".to_string(), serde_json::Value::Null);
            }
            let heavy_file = obj
                .get("file_attachment")
                .and_then(|v| v.as_object())
                .map(|att| is_heavy_data_url(att.get("url")))
                .unwrap_or(false);
            if heavy_file {
                obj.insert("file_attachment".to_string(), serde_json::Value::Null);
            }
        }
        compact.push(clone);
    }
    compact.reverse();
    compact
}
fn safe_media_url(raw: Option<&serde_json::Value>, allow_data_image: bool) -> Option<String> {
    let value = raw.and_then(|v| v.as_str())?.trim();
    if value.is_empty() || value.len() > 400_000 {
        return None;
    }
    let lower = value.to_lowercase();
    if lower.starts_with("https://") || lower.starts_with("http://") {
        return Some(value.to_string());
    }
    if allow_data_image {
        let prefixes = [
            "data:image/png;base64,",
            "data:image/jpeg;base64,",
            "data:image/jpg;base64,",
            "data:image/webp;base64,",
            "data:image/gif;base64,",
        ];
        if prefixes.iter().any(|prefix| lower.starts_with(prefix))
            && value
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || "+/=,;: \n\r\t".contains(c))
        {
            return Some(value.to_string());
        }
    }
    None
}

fn sanitize_id_array(raw: Option<&serde_json::Value>) -> Vec<String> {
    let mut seen = std::collections::HashSet::new();
    let mut out = Vec::new();
    if let Some(serde_json::Value::Array(items)) = raw {
        for item in items {
            if let Some(id) = item.as_str() {
                let trimmed = id.trim();
                if trimmed.is_empty() {
                    continue;
                }
                let clipped: String = trimmed.chars().take(160).collect();
                if seen.insert(clipped.clone()) {
                    out.push(clipped);
                }
                if out.len() >= 500 {
                    break;
                }
            }
        }
    }
    out
}

/// Port of `sanitizeCloudServer` (utils/communitySanitizer.ts).
#[tauri::command]
fn sanitize_cloud_server(raw: serde_json::Value) -> Option<serde_json::Value> {
    let obj = raw.as_object()?;
    let id = obj.get("id").and_then(|v| v.as_str()).unwrap_or("").trim().to_string();
    if id.is_empty() {
        return None;
    }
    if obj.get("deleted").and_then(|v| v.as_bool()).unwrap_or(false) {
        return Some(serde_json::json!({ "id": id.chars().take(160).collect::<String>(), "deleted": true }));
    }
    let name = obj.get("name").and_then(|v| v.as_str()).unwrap_or("").trim().to_string();
    if name.is_empty() {
        return None;
    }

    let mut channels = Vec::new();
    if let Some(serde_json::Value::Array(items)) = obj.get("channels") {
        for item in items.iter().take(100) {
            let Some(ch) = item.as_object() else { continue };
            let (Some(ch_id), Some(ch_name)) = (
                ch.get("id").and_then(|v| v.as_str()),
                ch.get("name").and_then(|v| v.as_str()),
            ) else {
                continue;
            };
            let mut out = ch.clone();
            out.insert("id".to_string(), serde_json::json!(ch_id.chars().take(160).collect::<String>()));
            out.insert("name".to_string(), serde_json::json!(ch_name.chars().take(80).collect::<String>()));
            let kind = ch.get("type").and_then(|v| v.as_str()).unwrap_or("text");
            let kind = if kind == "voice" || kind == "stage" { kind } else { "text" };
            out.insert("type".to_string(), serde_json::json!(kind));
            channels.push(serde_json::Value::Object(out));
        }
    }

    let bots = match obj.get("bots") {
        Some(serde_json::Value::Array(items)) => {
            let mut list = Vec::new();
            for item in items.iter().take(20) {
                let Some(bot) = item.as_object() else { continue };
                let (Some(bot_id), Some(bot_name)) = (
                    bot.get("id").and_then(|v| v.as_str()),
                    bot.get("name").and_then(|v| v.as_str()),
                ) else {
                    continue;
                };
                let mut out = bot.clone();
                out.insert("id".to_string(), serde_json::json!(bot_id.chars().take(120).collect::<String>()));
                out.insert("name".to_string(), serde_json::json!(bot_name.chars().take(80).collect::<String>()));
                match safe_media_url(bot.get("avatar"), true) {
                    Some(avatar) => {
                        out.insert("avatar".to_string(), serde_json::json!(avatar));
                    }
                    None => {
                        out.remove("avatar");
                    }
                }
                list.push(serde_json::Value::Object(out));
            }
            Some(list)
        }
        _ => None,
    };

    let raw_icon = obj
        .get("icon")
        .and_then(|v| v.as_str())
        .map(|s| s.chars().take(400_000).collect::<String>())
        .unwrap_or_else(|| "🎧".to_string());
    let safe_icon = if raw_icon.starts_with("http://")
        || raw_icon.starts_with("https://")
        || raw_icon.starts_with("data:image/")
    {
        safe_media_url(obj.get("icon"), true).unwrap_or_else(|| "🎧".to_string())
    } else {
        raw_icon.chars().take(24).collect::<String>()
    };

    let mut out = obj.clone();
    out.insert("id".to_string(), serde_json::json!(id.chars().take(160).collect::<String>()));
    out.insert("name".to_string(), serde_json::json!(name.chars().take(100).collect::<String>()));
    out.insert(
        "owner_id".to_string(),
        serde_json::json!(obj
            .get("owner_id")
            .and_then(|v| v.as_str())
            .map(|s| s.chars().take(160).collect::<String>())
            .unwrap_or_default()),
    );
    out.insert("icon".to_string(), serde_json::json!(safe_icon));
    match safe_media_url(obj.get("banner"), true) {
        Some(banner) => {
            out.insert("banner".to_string(), serde_json::json!(banner));
        }
        None => {
            out.remove("banner");
        }
    }
    out.insert("member_ids".to_string(), serde_json::json!(sanitize_id_array(obj.get("member_ids"))));
    out.insert("moderator_ids".to_string(), serde_json::json!(sanitize_id_array(obj.get("moderator_ids"))));
    out.insert("kicked_ids".to_string(), serde_json::json!(sanitize_id_array(obj.get("kicked_ids"))));
    out.insert("channels".to_string(), serde_json::Value::Array(channels));
    if let Some(bots) = bots {
        out.insert("bots".to_string(), serde_json::Value::Array(bots));
    }
    Some(serde_json::Value::Object(out))
}
// ---------------------------------------------------------------------------
// Message envelope decoding/sanitising (services/messageEnvelope.ts parity)
// ---------------------------------------------------------------------------

const MESSAGE_ENVELOPE_V2_PREFIX: &str = "\u{1f}spytify-msg-v2:";
const FILE_ATTACHMENT_CONTENT_PREFIX: &str = "\u{1f}spytify-file-v1:";
const MAX_CHAT_FILE_SIZE_LIMIT: i64 = 10 * 1024 * 1024;

fn is_valid_file_attachment(raw: Option<&serde_json::Value>) -> bool {
    match raw.and_then(|v| v.as_object()) {
        Some(obj) => {
            obj.get("name").and_then(|v| v.as_str()).is_some()
                && obj.get("mime_type").and_then(|v| v.as_str()).is_some()
                && obj.get("storage_path").and_then(|v| v.as_str()).is_some()
                && obj
                    .get("size")
                    .and_then(|v| v.as_f64())
                    .map(|size| size >= 0.0 && size <= MAX_CHAT_FILE_SIZE_LIMIT as f64)
                    .unwrap_or(false)
        }
        None => false,
    }
}

fn sanitize_file_attachment(raw: Option<&serde_json::Value>) -> Option<serde_json::Value> {
    let obj = raw?.as_object()?;
    let name = obj.get("name")?.as_str()?;
    let mime = obj.get("mime_type")?.as_str()?;
    let storage_path = obj.get("storage_path")?.as_str()?;
    if name.trim().is_empty() || storage_path.trim().is_empty() {
        return None;
    }
    let size = obj.get("size")?.as_f64()?;
    if !(0.0..=MAX_CHAT_FILE_SIZE_LIMIT as f64).contains(&size) {
        return None;
    }
    let mut out = serde_json::Map::new();
    out.insert("name".to_string(), serde_json::json!(name.chars().take(255).collect::<String>()));
    out.insert("mime_type".to_string(), serde_json::json!(mime.chars().take(128).collect::<String>()));
    out.insert("size".to_string(), serde_json::json!(size));
    out.insert(
        "storage_path".to_string(),
        serde_json::json!(storage_path.chars().take(512).collect::<String>()),
    );
    if let Some(url) = safe_media_url(obj.get("url"), false) {
        out.insert("url".to_string(), serde_json::json!(url));
    }
    if let Some(public_url) = safe_media_url(obj.get("public_url"), false) {
        out.insert("public_url".to_string(), serde_json::json!(public_url));
    }
    Some(serde_json::Value::Object(out))
}

fn sanitize_reply_ref(raw: Option<&serde_json::Value>) -> Option<serde_json::Value> {
    let obj = raw?.as_object()?;
    let id = obj.get("id")?.as_str()?;
    if id.is_empty() {
        return None;
    }
    let mut out = serde_json::Map::new();
    out.insert("id".to_string(), serde_json::json!(id.chars().take(128).collect::<String>()));
    out.insert(
        "display_name".to_string(),
        serde_json::json!(obj
            .get("display_name")
            .and_then(|v| v.as_str())
            .map(|s| s.chars().take(80).collect::<String>())
            .unwrap_or_else(|| "User".to_string())),
    );
    if let Some(username) = obj.get("username").and_then(|v| v.as_str()).filter(|s| !s.is_empty()) {
        out.insert("username".to_string(), serde_json::json!(username.chars().take(64).collect::<String>()));
    }
    out.insert(
        "content_preview".to_string(),
        serde_json::json!(obj
            .get("content_preview")
            .and_then(|v| v.as_str())
            .map(|s| s.chars().take(160).collect::<String>())
            .unwrap_or_default()),
    );
    if obj.get("has_image").and_then(|v| v.as_bool()).unwrap_or(false) {
        out.insert("has_image".to_string(), serde_json::json!(true));
    }
    if obj.get("has_file").and_then(|v| v.as_bool()).unwrap_or(false) {
        out.insert("has_file".to_string(), serde_json::json!(true));
    }
    if obj.get("has_album").and_then(|v| v.as_bool()).unwrap_or(false) {
        out.insert("has_album".to_string(), serde_json::json!(true));
    }
    Some(serde_json::Value::Object(out))
}

fn sanitize_reactions(raw: Option<&serde_json::Value>) -> Option<serde_json::Value> {
    let obj = raw?.as_object()?;
    let mut result = serde_json::Map::new();
    let mut emoji_count = 0usize;
    for (emoji, users) in obj {
        if emoji_count >= 12 {
            break;
        }
        if emoji.trim().is_empty() || emoji.chars().count() > 16 {
            continue;
        }
        let Some(users) = users.as_array() else { continue };
        let mut seen = std::collections::HashSet::new();
        let mut deduped: Vec<String> = Vec::new();
        for user in users {
            if let Some(id) = user.as_str() {
                let trimmed = id.trim();
                if trimmed.is_empty() {
                    continue;
                }
                if seen.insert(trimmed.to_string()) && deduped.len() < 200 {
                    deduped.push(trimmed.to_string());
                }
            }
        }
        if !deduped.is_empty() {
            emoji_count += 1;
            result.insert(emoji.clone(), serde_json::json!(deduped));
        }
    }
    if result.is_empty() {
        None
    } else {
        Some(serde_json::Value::Object(result))
    }
}

fn sanitize_edit_history(raw: Option<&serde_json::Value>) -> Option<serde_json::Value> {
    let items = raw?.as_array()?;
    if items.is_empty() {
        return None;
    }
    let mut cleaned: Vec<serde_json::Value> = Vec::new();
    for item in items {
        let Some(entry) = item.as_object() else { continue };
        let (Some(content), Some(edited_at)) = (
            entry.get("content").and_then(|v| v.as_str()),
            entry.get("edited_at").and_then(|v| v.as_str()),
        ) else {
            continue;
        };
        let edited_at: String = edited_at.trim().chars().take(64).collect();
        if edited_at.is_empty() {
            continue;
        }
        cleaned.push(serde_json::json!({
            "content": content.chars().take(2000).collect::<String>(),
            "edited_at": edited_at,
        }));
    }
    if cleaned.is_empty() {
        return None;
    }
    let start = cleaned.len().saturating_sub(20);
    Some(serde_json::Value::Array(cleaned[start..].to_vec()))
}

fn sanitize_shared_track_path(raw_path: Option<&serde_json::Value>, source: &str) -> Option<String> {
    let value = raw_path?.as_str()?.trim();
    if value.is_empty() || value.starts_with('-') || value.chars().any(|c| (c as u32) < 0x20 || (c as u32) == 0x7f) {
        return None;
    }
    if source == "soundcloud" || source == "audius" {
        if value.chars().any(|c| c.is_whitespace()) || !value.to_ascii_lowercase().starts_with("https://") {
            return None;
        }
        return Some(value.chars().take(1024).collect());
    }
    if source == "youtube" {
        if value.to_ascii_lowercase().starts_with("https://") {
            return if value.chars().any(|c| c.is_whitespace()) {
                None
            } else {
                Some(value.chars().take(1024).collect())
            };
        }
        let body = value.strip_prefix("yt_").unwrap_or(value);
        let valid = (6..=32).contains(&body.chars().count())
            && body.chars().all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-');
        return if valid { Some(value.to_string()) } else { None };
    }
    Some(value.chars().take(1024).collect())
}

fn sanitize_shared_album(raw: Option<&serde_json::Value>) -> Option<serde_json::Value> {
    let obj = raw?.as_object()?;
    let name = obj.get("name")?.as_str()?;
    let tracks = obj.get("tracks")?.as_array()?;
    let mut safe_tracks = Vec::new();
    for track in tracks.iter().take(50) {
        let Some(track) = track.as_object() else { continue };
        let source = match track.get("source").and_then(|v| v.as_str()) {
            Some("local") => "local",
            Some("soundcloud") => "soundcloud",
            Some("audius") => "audius",
            _ => "youtube",
        };
        let Some(path) = sanitize_shared_track_path(track.get("path_or_url"), source) else {
            continue;
        };
        let cover_art = track
            .get("cover_art")
            .and_then(|v| v.as_str())
            .filter(|c| !c.starts_with("data:"))
            .map(|c| c.chars().take(512).collect::<String>());
        safe_tracks.push(serde_json::json!({
            "id": track.get("id").and_then(|v| v.as_str()).map(|s| s.chars().take(160).collect::<String>()).unwrap_or_default(),
            "title": track.get("title").and_then(|v| v.as_str()).filter(|s| !s.trim().is_empty()).map(|s| s.chars().take(160).collect::<String>()).unwrap_or_else(|| "Unknown Track".to_string()),
            "artist": track.get("artist").and_then(|v| v.as_str()).filter(|s| !s.trim().is_empty()).map(|s| s.chars().take(120).collect::<String>()).unwrap_or_else(|| "Unknown Artist".to_string()),
            "album": track.get("album").and_then(|v| v.as_str()).map(|s| s.chars().take(120).collect::<String>()).unwrap_or_default(),
            "duration_secs": track.get("duration_secs").and_then(|v| v.as_f64()).filter(|v| v.is_finite()).unwrap_or(0.0),
            "path_or_url": path,
            "source": source,
            "cover_art": cover_art,
        }));
    }
    let cover_image = obj
        .get("cover_image")
        .and_then(|v| v.as_str())
        .filter(|c| !c.starts_with("data:") || c.len() <= 120_000)
        .map(|c| c.to_string());
    let mut out = serde_json::Map::new();
    out.insert(
        "id".to_string(),
        serde_json::json!(obj
            .get("id")
            .and_then(|v| v.as_str())
            .map(|s| s.chars().take(120).collect::<String>())
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| "alb_unknown".to_string())),
    );
    out.insert("name".to_string(), serde_json::json!(name.chars().take(100).collect::<String>()));
    if let Some(description) = obj.get("description").and_then(|v| v.as_str()).filter(|s| !s.is_empty()) {
        out.insert("description".to_string(), serde_json::json!(description.chars().take(200).collect::<String>()));
    }
    if let Some(cover) = cover_image {
        out.insert("cover_image".to_string(), serde_json::json!(cover));
    }
    if let Some(creator) = obj.get("creator_name").and_then(|v| v.as_str()).filter(|s| !s.is_empty()) {
        out.insert("creator_name".to_string(), serde_json::json!(creator.chars().take(80).collect::<String>()));
    }
    out.insert("tracks".to_string(), serde_json::Value::Array(safe_tracks));
    Some(serde_json::Value::Object(out))
}

/// Port of `decodeMessageEnvelope`: v2 envelope, legacy file envelope and plain text.
#[tauri::command]
fn decode_message_envelope(raw_content: String, existing_file: Option<serde_json::Value>) -> serde_json::Value {
    let safe_existing = if is_valid_file_attachment(existing_file.as_ref()) {
        existing_file.clone()
    } else {
        None
    };

    let legacy = |content: String, file: Option<serde_json::Value>, reactions: Option<serde_json::Value>, album: Option<serde_json::Value>| {
        serde_json::json!({
            "content": content,
            "file_attachment": file,
            "reply_to": serde_json::Value::Null,
            "reactions": reactions,
            "album_embed": album,
            "pinned": false,
            "pinned_by": serde_json::Value::Null,
            "pinned_at": serde_json::Value::Null,
            "edit_history": serde_json::Value::Null,
        })
    };

    if let Some(payload_raw) = raw_content.strip_prefix(MESSAGE_ENVELOPE_V2_PREFIX) {
        if let Ok(payload) = serde_json::from_str::<serde_json::Value>(payload_raw) {
            if let Some(content) = payload.get("content").and_then(|v| v.as_str()) {
                let pinned = payload.get("pinned").and_then(|v| v.as_bool()).unwrap_or(false);
                let file = if is_valid_file_attachment(payload.get("file_attachment")) {
                    payload.get("file_attachment").cloned()
                } else {
                    safe_existing.clone()
                };
                let reply = sanitize_reply_ref(payload.get("reply_to"));
                let reactions = sanitize_reactions(payload.get("reactions"));
                let album = sanitize_shared_album(payload.get("album_embed"));
                let pinned_by = if pinned {
                    payload
                        .get("pinned_by")
                        .and_then(|v| v.as_str())
                        .map(|s| s.chars().take(160).collect::<String>())
                } else {
                    None
                };
                let pinned_at = if pinned {
                    payload
                        .get("pinned_at")
                        .and_then(|v| v.as_str())
                        .map(|s| s.chars().take(64).collect::<String>())
                } else {
                    None
                };
                let edit_history = sanitize_edit_history(payload.get("edit_history"));
                return serde_json::json!({
                    "content": content,
                    "file_attachment": file,
                    "reply_to": reply,
                    "reactions": reactions,
                    "album_embed": album,
                    "pinned": pinned,
                    "pinned_by": pinned_by,
                    "pinned_at": pinned_at,
                    "edit_history": edit_history,
                });
            }
        }
        return legacy(raw_content.clone(), safe_existing, None, None);
    }

    if let Some(payload_raw) = raw_content.strip_prefix(FILE_ATTACHMENT_CONTENT_PREFIX) {
        if let Ok(payload) = serde_json::from_str::<serde_json::Value>(payload_raw) {
            if let Some(content) = payload.get("content").and_then(|v| v.as_str()) {
                if is_valid_file_attachment(payload.get("file_attachment")) {
                    return legacy(
                        content.to_string(),
                        payload.get("file_attachment").cloned(),
                        None,
                        None,
                    );
                }
            }
        }
    }

    legacy(raw_content, safe_existing, None, None)
}
fn url_host(value: &str) -> Option<String> {
    let lower = value.to_ascii_lowercase();
    let rest = lower.strip_prefix("https://")?;
    let host = rest
        .split(['/', '?', '#'])
        .next()
        .unwrap_or("")
        .split('@')
        .last()
        .unwrap_or("")
        .split(':')
        .next()
        .unwrap_or("");
    if host.is_empty() {
        None
    } else {
        Some(host.to_string())
    }
}

fn sanitize_track_path_or_url(raw: Option<&serde_json::Value>, source: &str) -> Option<String> {
    let value = raw?.as_str()?.trim();
    if value.is_empty()
        || value.starts_with('-')
        || value.chars().any(|c| (c as u32) < 0x20 || (c as u32) == 0x7f)
    {
        return None;
    }
    let lower = value.to_ascii_lowercase();
    if matches!(source, "soundcloud" | "audius" | "catalog") {
        if value.chars().any(|c| c.is_whitespace()) || !lower.starts_with("https://") {
            return None;
        }
        return Some(value.chars().take(1024).collect());
    }
    if source == "youtube" {
        if lower.starts_with("https://") {
            if value.chars().any(|c| c.is_whitespace()) {
                return None;
            }
            let host = url_host(value)?;
            let allowed = [
                "youtube.com",
                "www.youtube.com",
                "m.youtube.com",
                "music.youtube.com",
                "youtu.be",
            ];
            return if allowed.contains(&host.as_str()) {
                Some(value.chars().take(1024).collect())
            } else {
                None
            };
        }
        let body = value.strip_prefix("yt_").unwrap_or(value);
        let valid = (6..=32).contains(&body.chars().count())
            && body.chars().all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-');
        return if valid { Some(value.to_string()) } else { None };
    }
    Some(value.chars().take(1024).collect())
}

fn sanitize_track_embed(raw: Option<&serde_json::Value>) -> Option<serde_json::Value> {
    let obj = raw?.as_object()?;
    let title = obj.get("title")?.as_str()?;
    if title.trim().is_empty() {
        return None;
    }
    let source = match obj.get("source").and_then(|v| v.as_str()) {
        Some(s @ ("local" | "youtube" | "soundcloud" | "audius" | "catalog")) => s,
        _ => "youtube",
    };
    let path = sanitize_track_path_or_url(obj.get("path_or_url"), source)?;
    let duration = obj
        .get("duration_secs")
        .and_then(|v| v.as_f64())
        .filter(|d| d.is_finite() && *d >= 0.0)
        .map(|d| d.min(86_400.0 * 7.0))
        .unwrap_or(0.0);
    let now_ms = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0);
    let id = obj
        .get("id")
        .and_then(|v| v.as_str())
        .map(|s| s.chars().take(160).collect::<String>())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| format!("tr_{}", now_ms));
    let artist = obj
        .get("artist")
        .and_then(|v| v.as_str())
        .map(|s| s.trim())
        .filter(|s| !s.is_empty())
        .map(|s| s.chars().take(140).collect::<String>())
        .unwrap_or_else(|| "Unknown Artist".to_string());
    Some(serde_json::json!({
        "id": id,
        "title": title.chars().take(200).collect::<String>(),
        "artist": artist,
        "album": obj.get("album").and_then(|v| v.as_str()).map(|s| s.chars().take(140).collect::<String>()).unwrap_or_default(),
        "duration_secs": duration,
        "path_or_url": path,
        "cover_art": safe_media_url(obj.get("cover_art"), false),
        "source": source,
        "is_downloaded": obj.get("is_downloaded").and_then(|v| v.as_bool()).unwrap_or(false),
    }))
}

/// Port of `sanitizeCloudMessageRow` (utils/communitySanitizer.ts).
#[tauri::command]
fn sanitize_cloud_message_row_native(row: serde_json::Value) -> serde_json::Value {
    let now_ms = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0);
    let Some(obj) = row.as_object() else {
        return serde_json::json!({
            "id": format!("invalid_{}", now_ms),
            "room_id": "",
            "sender_id": "",
            "receiver_id": "",
            "sender_username": "operative",
            "sender_display_name": "Operative",
            "sender_avatar": null,
            "content": "",
            "track_embed": null,
            "image_url": null,
            "file_attachment": null,
            "created_at": "",
        });
    };

    let raw_content: String = obj
        .get("content")
        .and_then(|v| v.as_str())
        .map(|s| s.chars().take(24_000).collect())
        .unwrap_or_default();
    let safe_db_file = sanitize_file_attachment(obj.get("file_attachment"));
    let decoded = decode_message_envelope(raw_content.clone(), safe_db_file.clone());

    let coerce = |key: &str, max: usize, fallback: &str| -> String {
        obj.get(key)
            .and_then(|v| v.as_str())
            .map(|s| s.chars().take(max).collect::<String>())
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| fallback.to_string())
    };
    let sender_username = coerce("sender_username", 80, "operative");
    let sender_display_name = {
        let display = coerce("sender_display_name", 100, "");
        if display.is_empty() {
            coerce("sender_username", 80, "Operative")
        } else {
            display
        }
    };

    let decoded_file = decoded.get("file_attachment").and_then(|v| sanitize_file_attachment(Some(v)));
    let mut out = obj.clone();
    out.insert("id".to_string(), serde_json::json!(coerce("id", 160, &format!("msg_{}", now_ms))));
    out.insert("room_id".to_string(), serde_json::json!(coerce("room_id", 180, "")));
    out.insert("sender_id".to_string(), serde_json::json!(coerce("sender_id", 160, "")));
    out.insert("receiver_id".to_string(), serde_json::json!(coerce("receiver_id", 160, "")));
    out.insert("sender_username".to_string(), serde_json::json!(sender_username));
    out.insert("sender_display_name".to_string(), serde_json::json!(sender_display_name));
    match safe_media_url(obj.get("sender_avatar"), true) {
        Some(avatar) => {
            out.insert("sender_avatar".to_string(), serde_json::json!(avatar));
        }
        None => {
            out.insert("sender_avatar".to_string(), serde_json::Value::Null);
        }
    }
    out.insert(
        "content".to_string(),
        serde_json::json!(decoded
            .get("content")
            .and_then(|v| v.as_str())
            .map(|s| s.chars().take(12_000).collect::<String>())
            .unwrap_or_default()),
    );
    match sanitize_track_embed(obj.get("track_embed")) {
        Some(track) => {
            out.insert("track_embed".to_string(), track);
        }
        None => {
            out.insert("track_embed".to_string(), serde_json::Value::Null);
        }
    }
    match safe_media_url(obj.get("image_url"), true) {
        Some(image) => {
            out.insert("image_url".to_string(), serde_json::json!(image));
        }
        None => {
            out.insert("image_url".to_string(), serde_json::Value::Null);
        }
    }
    match decoded_file {
        Some(file) => {
            out.insert("file_attachment".to_string(), file);
        }
        None => {
            out.insert("file_attachment".to_string(), serde_json::Value::Null);
        }
    }
    for (key, decoded_key) in [
        ("reply_to", "reply_to"),
        ("reactions", "reactions"),
        ("album_embed", "album_embed"),
        ("edit_history", "edit_history"),
    ] {
        match decoded.get(decoded_key) {
            Some(value) if !value.is_null() => {
                out.insert(key.to_string(), value.clone());
            }
            _ => {
                out.remove(key);
            }
        }
    }
    out.insert(
        "pinned".to_string(),
        serde_json::json!(decoded.get("pinned").and_then(|v| v.as_bool()).unwrap_or(false)),
    );
    for key in ["pinned_by", "pinned_at"] {
        match decoded.get(key) {
            Some(value) if !value.is_null() => {
                out.insert(key.to_string(), value.clone());
            }
            _ => {
                out.insert(key.to_string(), serde_json::Value::Null);
            }
        }
    }
    let has_edit_history = out
        .get("edit_history")
        .and_then(|v| v.as_array())
        .map(|a| !a.is_empty())
        .unwrap_or(false);
    out.insert("edited".to_string(), serde_json::json!(has_edit_history));
    out.insert("created_at".to_string(), serde_json::json!(coerce("created_at", 64, "")));
    match obj.get("sent_at").and_then(|v| v.as_str()) {
        Some(sent_at) => {
            out.insert("sent_at".to_string(), serde_json::json!(sent_at.chars().take(64).collect::<String>()));
        }
        None => {
            out.remove("sent_at");
        }
    }
    serde_json::Value::Object(out)
}
/// Port of `sanitizeRealtimeCommunityMessage`: validates a realtime broadcast
/// payload before it reaches UI state.
#[tauri::command]
fn sanitize_realtime_community_message(raw: serde_json::Value) -> Option<serde_json::Value> {
    let obj = raw.as_object()?;
    let id = obj.get("id").and_then(|v| v.as_str())?.trim().to_string();
    if id.is_empty() {
        return None;
    }
    let coerce = |key: &str, max: usize, fallback: &str| -> String {
        obj.get(key)
            .and_then(|v| v.as_str())
            .map(|s| s.chars().take(max).collect::<String>())
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| fallback.to_string())
    };
    let raw_content: String = obj
        .get("content")
        .and_then(|v| v.as_str())
        .map(|s| s.chars().take(24_000).collect())
        .unwrap_or_default();
    let safe_file = sanitize_file_attachment(obj.get("file_attachment"));
    let decoded = decode_message_envelope(raw_content, safe_file);

    let pinned = decoded.get("pinned").and_then(|v| v.as_bool()).unwrap_or(false)
        || obj.get("pinned").and_then(|v| v.as_bool()).unwrap_or(false);
    let username = coerce("username", 80, "operative");
    let display_name = {
        let display = coerce("display_name", 100, "");
        if display.is_empty() {
            coerce("username", 80, "Operative")
        } else {
            display
        }
    };
    let decoded_reply = decoded.get("reply_to").filter(|v| !v.is_null()).cloned();
    let reply = decoded_reply.or_else(|| sanitize_reply_ref(obj.get("reply_to")));
    let decoded_reactions = decoded.get("reactions").filter(|v| !v.is_null()).cloned();
    let reactions = decoded_reactions.or_else(|| sanitize_reactions(obj.get("reactions")));
    let edit_history = decoded.get("edit_history").filter(|v| !v.is_null()).cloned();
    let has_edit_history = edit_history
        .as_ref()
        .and_then(|v| v.as_array())
        .map(|a| !a.is_empty())
        .unwrap_or(false);
    let edited = has_edit_history || obj.get("edited").and_then(|v| v.as_bool()).unwrap_or(false);
    let pinned_by = decoded
        .get("pinned_by")
        .filter(|v| !v.is_null())
        .cloned()
        .unwrap_or_else(|| {
            if pinned {
                obj.get("pinned_by")
                    .and_then(|v| v.as_str())
                    .map(|s| serde_json::json!(s.chars().take(160).collect::<String>()))
                    .unwrap_or(serde_json::Value::Null)
            } else {
                serde_json::Value::Null
            }
        });
    let pinned_at = decoded
        .get("pinned_at")
        .filter(|v| !v.is_null())
        .cloned()
        .unwrap_or_else(|| {
            if pinned {
                obj.get("pinned_at")
                    .and_then(|v| v.as_str())
                    .map(|s| serde_json::json!(s.chars().take(64).collect::<String>()))
                    .unwrap_or(serde_json::Value::Null)
            } else {
                serde_json::Value::Null
            }
        });

    let mut out = obj.clone();
    out.insert("id".to_string(), serde_json::json!(id.chars().take(160).collect::<String>()));
    out.insert(
        "server_id".to_string(),
        serde_json::json!(obj
            .get("server_id")
            .and_then(|v| v.as_str())
            .map(|s| s.chars().take(160).collect::<String>())
            .unwrap_or_default()),
    );
    out.insert(
        "channel_id".to_string(),
        serde_json::json!(obj
            .get("channel_id")
            .and_then(|v| v.as_str())
            .map(|s| s.chars().take(160).collect::<String>())
            .unwrap_or_default()),
    );
    out.insert("user_id".to_string(), serde_json::json!(coerce("user_id", 160, "")));
    out.insert("username".to_string(), serde_json::json!(username));
    out.insert("display_name".to_string(), serde_json::json!(display_name));
    out.insert(
        "avatar".to_string(),
        match safe_media_url(obj.get("avatar"), true) {
            Some(avatar) => serde_json::json!(avatar),
            None => serde_json::Value::Null,
        },
    );
    out.insert(
        "content".to_string(),
        serde_json::json!(decoded
            .get("content")
            .and_then(|v| v.as_str())
            .map(|s| s.chars().take(12_000).collect::<String>())
            .unwrap_or_default()),
    );
    match safe_media_url(obj.get("image_url"), true) {
        Some(image) => {
            out.insert("image_url".to_string(), serde_json::json!(image));
        }
        None => {
            out.remove("image_url");
        }
    }
    out.insert(
        "track_embed".to_string(),
        sanitize_track_embed(obj.get("track_embed")).unwrap_or(serde_json::Value::Null),
    );
    out.insert(
        "file_attachment".to_string(),
        decoded
            .get("file_attachment")
            .and_then(|v| sanitize_file_attachment(Some(v)))
            .unwrap_or(serde_json::Value::Null),
    );
    match reply {
        Some(reply) => {
            out.insert("reply_to".to_string(), reply);
        }
        None => {
            out.remove("reply_to");
        }
    }
    match reactions {
        Some(reactions) => {
            out.insert("reactions".to_string(), reactions);
        }
        None => {
            out.remove("reactions");
        }
    }
    out.insert(
        "album_embed".to_string(),
        decoded.get("album_embed").cloned().unwrap_or(serde_json::Value::Null),
    );
    out.insert("pinned".to_string(), serde_json::json!(pinned));
    out.insert("pinned_by".to_string(), pinned_by);
    out.insert("pinned_at".to_string(), pinned_at);
    out.insert("edited".to_string(), serde_json::json!(edited));
    match edit_history {
        Some(history) => {
            out.insert("edit_history".to_string(), history);
        }
        None => {
            out.remove("edit_history");
        }
    }
    out.insert("created_at".to_string(), serde_json::json!(coerce("created_at", 64, "")));
    Some(serde_json::Value::Object(out))
}
/// Port of `parseLrc` (services/lyricsService.ts): parses `[mm:ss.xx] text`
/// lines into time-sorted lyric lines.
#[tauri::command]
fn parse_lrc(lrc_text: String) -> Vec<serde_json::Value> {
    fn parse_line(line: &str) -> Option<(f64, String)> {
        let open = line.find('[')?;
        let rest = &line[open + 1..];
        let close = rest.find(']')?;
        let stamp = &rest[..close];
        let text = rest[close + 1..].trim();
        if text.is_empty() {
            return None;
        }
        let (minutes_raw, seconds_raw) = stamp.split_once(':')?;
        if minutes_raw.is_empty() || minutes_raw.len() > 2 || !minutes_raw.chars().all(|c| c.is_ascii_digit()) {
            return None;
        }
        let (secs_part, frac_part) = match seconds_raw.split_once('.') {
            Some((s, f)) => (s, Some(f)),
            None => (seconds_raw, None),
        };
        if secs_part.len() != 2 || !secs_part.chars().all(|c| c.is_ascii_digit()) {
            return None;
        }
        let frac = match frac_part {
            Some(frac) => {
                if frac.is_empty() || frac.len() > 3 || !frac.chars().all(|c| c.is_ascii_digit()) {
                    return None;
                }
                format!("0.{}", frac).parse::<f64>().ok()?
            }
            None => 0.0,
        };
        let minutes = minutes_raw.parse::<f64>().ok()?;
        let seconds = secs_part.parse::<f64>().ok()?;
        Some((minutes * 60.0 + seconds + frac, text.to_string()))
    }

    let mut out: Vec<(f64, String)> = Vec::new();
    for raw in lrc_text.split('\n') {
        if let Some(parsed) = parse_line(raw.trim()) {
            out.push(parsed);
        }
    }
    out.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(std::cmp::Ordering::Equal));
    out.into_iter()
        .map(|(time, text)| serde_json::json!({ "time": time, "text": text }))
        .collect()
}
// ---------------------------------------------------------------------------
// Smart DJ related-track scoring (utils/trackUtils.ts parity)
// ---------------------------------------------------------------------------

fn contains_any_str(haystack: &str, needles: &[String]) -> bool {
    needles.iter().any(|needle| !needle.is_empty() && haystack.contains(needle.as_str()))
}

fn normalize_artist_name(artist: &str) -> String {
    let lowered = artist.to_lowercase();
    let stripped = lowered
        .replace("- topic", "")
        .split_whitespace()
        .filter(|token| {
            !matches!(
                *token,
                "official" | "vevo" | "music" | "records" | "channel" | "entertainment"
            )
        })
        .collect::<Vec<_>>()
        .join(" ");
    stripped.trim().to_string()
}

fn same_artist_name(a: &str, b: &str) -> bool {
    let a = normalize_artist_name(a);
    let b = normalize_artist_name(b);
    if a.chars().count() < 2 || b.chars().count() < 2 || a == "unknown" || b == "unknown" {
        return false;
    }
    a == b || a.contains(&b) || b.contains(&a)
}

fn track_field<'a>(item: &'a serde_json::Value, key: &str) -> &'a str {
    item.get(key).and_then(|v| v.as_str()).unwrap_or("")
}

fn is_long_form(item: &serde_json::Value, long_form: &[String]) -> bool {
    let combined = format!(
        "{} {} {}",
        track_field(item, "title"),
        track_field(item, "artist"),
        track_field(item, "album")
    )
    .to_lowercase();
    contains_any_str(&combined, long_form)
}

fn has_music_signal(item: &serde_json::Value, music_signal: &[String]) -> bool {
    let combined = format!(
        "{} {}",
        track_field(item, "title"),
        track_field(item, "artist")
    )
    .to_lowercase();
    contains_any_str(&combined, music_signal)
}

fn playlist_match(
    item: &serde_json::Value,
    user_tracks: &[serde_json::Value],
) -> bool {
    let norm_title = track_field(item, "title").trim().to_lowercase();
    let norm_id = track_field(item, "url_or_id").trim().to_lowercase();
    user_tracks.iter().any(|track| {
        let t_title = track_field(track, "title").trim().to_lowercase();
        let t_id = track_field(track, "id").to_lowercase();
        let t_path = track_field(track, "path_or_url").to_lowercase();
        if !norm_title.is_empty()
            && (t_title == norm_title
                || t_title.contains(&norm_title)
                || norm_title.contains(&t_title))
        {
            return true;
        }
        if !norm_id.is_empty() && (t_id == norm_id || t_path == norm_id || t_id.contains(&norm_id)) {
            return true;
        }
        false
    })
}

/// Rust port of the Smart DJ `get_related_tracks` post-processing: filters
/// non-music candidates, scores them (same artist / long-form / music signal /
/// playlist match) and returns the ordered list.
#[tauri::command]
fn score_related_tracks(
    target: serde_json::Value,
    candidates: Vec<serde_json::Value>,
    user_tracks: Vec<serde_json::Value>,
    non_music_title: Vec<String>,
    non_music_artist: Vec<String>,
    conditional_non_music: Vec<String>,
    music_signal: Vec<String>,
    long_form: Vec<String>,
    discovery_token: String,
    allow_long: bool,
    recommend_mode_mix: bool,
) -> Vec<serde_json::Value> {
    let cur_title = track_field(&target, "title").to_lowercase();
    let cur_title = cur_title.trim().to_string();
    let cur_artist = track_field(&target, "artist");
    let cur_url = track_field(&target, "path_or_url").to_lowercase();
    let cur_url = cur_url.trim().to_string();
    let cur_id = track_field(&target, "id").to_lowercase();
    let cur_id = cur_id.trim().to_string();
    let discovery = discovery_token.to_lowercase();

    let mut scored: Vec<(serde_json::Value, i64)> = Vec::new();
    for candidate in candidates {
        // 1. Filter out the exact track currently playing & non-music videos.
        let source = track_field(&candidate, "source");
        if source != "local" {
            let title_low = track_field(&candidate, "title").to_lowercase();
            let artist_low = track_field(&candidate, "artist").to_lowercase();
            if contains_any_str(&title_low, &non_music_title) {
                continue;
            }
            if contains_any_str(&artist_low, &non_music_artist) {
                continue;
            }
            let long_form_candidate = is_long_form(&candidate, &long_form);
            if !discovery.is_empty()
                && title_low.contains(&discovery)
                && !has_music_signal(&candidate, &music_signal)
                && !long_form_candidate
            {
                continue;
            }
            if contains_any_str(&title_low, &conditional_non_music) && !long_form_candidate {
                continue;
            }
            let duration = candidate
                .get("duration_secs")
                .and_then(|v| v.as_f64())
                .unwrap_or(0.0);
            if duration > 0.0 && duration < 45.0 {
                continue;
            }
            let long_form_allowed = allow_long || long_form_candidate;
            if duration > 900.0 && !long_form_allowed {
                continue;
            }
        }

        let r_title = track_field(&candidate, "title").to_lowercase();
        let r_title = r_title.trim().to_string();
        let r_url = track_field(&candidate, "url_or_id").to_lowercase();
        let r_url = r_url.trim().to_string();
        if !cur_url.is_empty() && r_url == cur_url {
            continue;
        }
        if !cur_id.is_empty() && (cur_id == r_url || cur_id.contains(&r_url)) {
            continue;
        }
        if r_title == cur_title {
            continue;
        }

        // 2. Score the remaining candidates.
        let mut score = 0i64;
        if same_artist_name(cur_artist, track_field(&candidate, "artist")) {
            score += 100;
        }
        if allow_long && is_long_form(&candidate, &long_form) {
            score += 30;
        }
        if has_music_signal(&candidate, &music_signal) {
            score += 20;
        }
        if recommend_mode_mix
            && !user_tracks.is_empty()
            && playlist_match(&candidate, &user_tracks)
        {
            score += 50;
        }
        scored.push((candidate, score));
    }

    scored.sort_by(|a, b| b.1.cmp(&a.1));
    scored.into_iter().map(|(item, _)| item).collect()
}
// ---------------------------------------------------------------------------
// Hardware acceleration preference (WebView2 GPU on/off)
// ---------------------------------------------------------------------------

fn gpu_pref_file() -> std::path::PathBuf {
    #[cfg(target_os = "windows")]
    {
        let base = std::env::var("APPDATA")
            .map(std::path::PathBuf::from)
            .unwrap_or_else(|_| std::env::temp_dir());
        return base.join("snutify").join("hardware-acceleration");
    }
    #[cfg(not(target_os = "windows"))]
    {
        let base = std::env::var("HOME")
            .map(std::path::PathBuf::from)
            .unwrap_or_else(|_| std::env::temp_dir());
        base.join(".spytify").join("hardware-acceleration")
    }
}

pub fn is_gpu_acceleration_enabled() -> bool {
    match std::fs::read_to_string(gpu_pref_file()) {
        Ok(raw) => raw.trim() != "0",
        Err(_) => true,
    }
}

fn set_gpu_acceleration_enabled(enabled: bool) -> Result<(), String> {
    let path = gpu_pref_file();
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    std::fs::write(&path, if enabled { "1" } else { "0" }).map_err(|e| e.to_string())
}

#[tauri::command]
fn get_gpu_acceleration_pref() -> bool {
    is_gpu_acceleration_enabled()
}

#[tauri::command]
fn set_gpu_acceleration_pref(enabled: bool) -> Result<bool, String> {
    set_gpu_acceleration_enabled(enabled)?;
    Ok(enabled)
}

#[tauri::command]
fn restart_app(app: tauri::AppHandle) {
    if let Ok(exe) = std::env::current_exe() {
        let _ = std::process::Command::new(exe).spawn();
    }
    app.exit(0);
}

/// Args appended when the user disables hardware acceleration.
pub fn gpu_accel_disable_args() -> &'static str {
    "--disable-gpu --disable-gpu-compositing --disable-gpu-rasterization --disable-accelerated-2d-canvas --disable-accelerated-video-decode"
}
/// Base WebView2 arguments (kept in Rust so the in-app Hardware acceleration
/// toggle can add/remove GPU flags before the webview is created).
pub fn webview_base_args() -> &'static str {
    "--autoplay-policy=no-user-gesture-required --hide-media-capture-notification --disable-features=Translate,OptimizationHints,MediaRouter,TabCaptureNotification,msWebOOUI,msPdfOOUI,msSmartScreenProtection --enable-features=CanvasOopRasterization --disk-cache-size=67108864 --media-cache-size=67108864 --disable-background-networking --disable-component-update --disable-domain-reliability --disable-sync --js-flags=--max-old-space-size=512 --disable-extensions --disable-speech-api --disable-breakpad --renderer-process-limit=2 --enable-gpu-rasterization --enable-zero-copy --enable-accelerated-video-decode --enable-accelerated-2d-canvas --enable-gpu-compositing --ignore-gpu-blocklist"
}
pub fn compute_webview_args() -> String {
    let mut args = webview_base_args().to_string();
    if !args.contains("AllowWgcWindowCapturer") {
        args.push(' ');
        args.push_str("--enable-features=AllowWgcWindowCapturer,AllowWgcDesktopCapturer");
    }
    if !is_gpu_acceleration_enabled() && !args.contains("--disable-gpu ") {
        args.push(' ');
        args.push_str(gpu_accel_disable_args());
    }
    args
}
// ---------------------------------------------------------------------------
// Daily/Weekly mix selection plan (shuffle + dedupe + hero/mosaic covers).
// Text templates stay in JS; the heavy pool scanning runs here.
// ---------------------------------------------------------------------------

fn norm_mix_key(raw: &str) -> String {
    raw.split_whitespace().collect::<Vec<_>>().join(" ").trim().to_lowercase()
}

fn dedupe_selection(items: &[serde_json::Value], limit: usize) -> Vec<serde_json::Value> {
    use std::collections::HashSet;
    let mut seen_ids: HashSet<String> = HashSet::new();
    let mut seen_titles: HashSet<String> = HashSet::new();
    let mut out = Vec::new();
    for item in items {
        let url = item.get("url_or_id").and_then(|v| v.as_str()).unwrap_or("");
        let title = item.get("title").and_then(|v| v.as_str()).unwrap_or("");
        if url.is_empty() || title.is_empty() {
            continue;
        }
        let artist = item.get("artist").and_then(|v| v.as_str()).unwrap_or("");
        let id_key = norm_mix_key(url);
        let title_key = format!("{}::{}", norm_mix_key(title), norm_mix_key(artist));
        if seen_ids.contains(&id_key) || seen_titles.contains(&title_key) {
            continue;
        }
        seen_ids.insert(id_key);
        seen_titles.insert(title_key);
        out.push(item.clone());
        if out.len() >= limit {
            break;
        }
    }
    out
}

fn mosaic_covers(tracks: &[serde_json::Value]) -> Vec<serde_json::Value> {
    use std::collections::HashSet;
    let mut seen: HashSet<String> = HashSet::new();
    let mut covers = Vec::new();
    for track in tracks {
        let thumb = track
            .get("thumbnail")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .trim()
            .to_string();
        if thumb.is_empty() || seen.contains(&thumb) {
            continue;
        }
        seen.insert(thumb.clone());
        covers.push(serde_json::Value::String(thumb));
        if covers.len() >= 4 {
            break;
        }
    }
    covers
}

fn hero_cover(
    tracks: &[serde_json::Value],
    used: &mut std::collections::HashSet<String>,
    fallbacks: &[Option<String>],
) -> Option<String> {
    let mut candidates: Vec<String> = Vec::new();
    for track in tracks {
        let thumb = track
            .get("thumbnail")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .trim()
            .to_string();
        if !thumb.is_empty() {
            candidates.push(thumb);
        }
    }
    for extra in fallbacks {
        if let Some(url) = extra {
            let trimmed = url.trim().to_string();
            if !trimmed.is_empty() {
                candidates.push(trimmed);
            }
        }
    }
    for candidate in &candidates {
        if !used.contains(candidate) {
            used.insert(candidate.clone());
            return Some(candidate.clone());
        }
    }
    candidates.first().cloned()
}

fn json_array(pool: &serde_json::Value, key: &str) -> Vec<serde_json::Value> {
    pool.get(key)
        .and_then(|v| v.as_array())
        .cloned()
        .unwrap_or_default()
}

fn mix_selection(
    tracks: Vec<serde_json::Value>,
    used: &mut std::collections::HashSet<String>,
    fallback: Option<String>,
) -> serde_json::Value {
    let covers = mosaic_covers(&tracks);
    let hero = hero_cover(&tracks, used, &[fallback]);
    serde_json::json!({ "tracks": tracks, "heroCover": hero, "mosaicCovers": covers })
}

fn curated_flat(curated: &serde_json::Value, cats: &[&str]) -> Vec<serde_json::Value> {
    let mut out = Vec::new();
    for cat in cats {
        if let Some(arr) = curated.get(*cat).and_then(|v| v.as_array()) {
            out.extend(arr.iter().cloned());
        }
    }
    out
}

/// Builds the Daily/Weekly mix track selections (7 mixes) in one native pass.
#[tauri::command]
fn build_mix_plan(
    pools: serde_json::Value,
    series: String,
    seed_base: String,
    curated_by_category: serde_json::Value,
    recent_avatars: Vec<Option<String>>,
) -> serde_json::Value {
    let mut used: std::collections::HashSet<String> = std::collections::HashSet::new();
    let avatar = |idx: usize| recent_avatars.get(idx).cloned().flatten();
    let daily = series == "daily";
    let seed = |suffix: &str| -> String {
        if daily {
            format!("daily:{}:{}", seed_base, suffix)
        } else {
            format!("{}:{}", seed_base, suffix)
        }
    };

    let fav = json_array(&pools, "favResults");
    let history = json_array(&pools, "historyResults");
    let all_curated = json_array(&pools, "allCuratedPool");
    let taste_curated = json_array(&pools, "tasteCurated");
    let discovery = json_array(&pools, "discoverySource");
    let replay_ranked = json_array(&pools, "replayRanked");
    let chill_curated = json_array(&pools, "chillCuratedPool");
    let chill_user = json_array(&pools, "chillUserPool");
    let energy_curated = json_array(&pools, "energyCuratedPool");
    let energy_user = json_array(&pools, "energyUserPool");

    let mut mixes: Vec<serde_json::Value> = Vec::new();

    if daily {
        // 01 Today's blend
        let mut items: Vec<serde_json::Value> = Vec::new();
        let primary_pool: Vec<serde_json::Value> = fav.iter().chain(taste_curated.iter()).cloned().collect();
        let primary = seeded_shuffle(primary_pool, seed("01:primary"));
        items.extend(primary.into_iter().take(8));
        items.extend(seeded_shuffle(all_curated.clone(), seed("01:fill")));
        mixes.push(mix_selection(dedupe_selection(&items, 14), &mut used, avatar(0)));

        // 02 Discovery
        let fresh = dedupe_selection(&seeded_shuffle(discovery.clone(), seed("02:discovery")), 14);
        mixes.push(mix_selection(fresh, &mut used, avatar(1)));

        // 03 Chill
        let mut chill_items: Vec<serde_json::Value> = Vec::new();
        chill_items.extend(seeded_shuffle(chill_user.clone(), seed("03:user")).into_iter().take(5));
        let chill_pool = if chill_curated.is_empty() { all_curated.clone() } else { chill_curated.clone() };
        chill_items.extend(seeded_shuffle(chill_pool, seed("03:pool")));
        mixes.push(mix_selection(dedupe_selection(&chill_items, 14), &mut used, avatar(2)));

        // 04 Energy
        let mut energy_items: Vec<serde_json::Value> = Vec::new();
        energy_items.extend(seeded_shuffle(energy_user.clone(), seed("04:user")).into_iter().take(5));
        let energy_pool = if energy_curated.is_empty() { all_curated.clone() } else { energy_curated.clone() };
        energy_items.extend(seeded_shuffle(energy_pool, seed("04:pool")));
        mixes.push(mix_selection(dedupe_selection(&energy_items, 14), &mut used, avatar(3)));

        // 05 Asia & Global
        let global_cats = curated_flat(&curated_by_category, &["vpop", "kpop", "jpop", "usuk"]);
        let global_pool = if global_cats.len() >= 8 { dedupe_selection(&global_cats, 60) } else { all_curated.clone() };
        let global_tracks = dedupe_selection(&seeded_shuffle(global_pool, seed("05:global")), 14);
        mixes.push(mix_selection(global_tracks, &mut used, avatar(4)));

        // 06 Replay
        let mut replay_items: Vec<serde_json::Value> = replay_ranked.clone();
        replay_items.extend(fav.clone());
        let replay_seeded = dedupe_selection(&replay_items, 14);
        let replay_tracks = if replay_seeded.len() >= 8 {
            replay_seeded.clone()
        } else {
            let mut items = replay_seeded.clone();
            items.extend(seeded_shuffle(all_curated.clone(), seed("06:replay")));
            dedupe_selection(&items, 14)
        };
        mixes.push(mix_selection(replay_tracks, &mut used, avatar(5)));

        // 07 Late night
        let night_cats: Vec<serde_json::Value> = curated_flat(
            &curated_by_category,
            &["nightdrive", "lofi", "working", "cortisol"],
        )
        .into_iter()
        .filter(is_music_only)
        .collect();
        let night_pool = if night_cats.len() >= 8 { night_cats } else { all_curated.clone() };
        let night_tracks = dedupe_selection(&seeded_shuffle(night_pool, seed("07:night")), 14);
        mixes.push(mix_selection(night_tracks, &mut used, avatar(6)));
    } else {
        // 01 Taste blend
        let mut items: Vec<serde_json::Value> = Vec::new();
        let primary_pool: Vec<serde_json::Value> = taste_curated.iter().chain(fav.iter()).cloned().collect();
        items.extend(seeded_shuffle(primary_pool, seed("mix01:primary")).into_iter().take(10));
        items.extend(seeded_shuffle(all_curated.clone(), seed("mix01:fill")));
        mixes.push(mix_selection(dedupe_selection(&items, 14), &mut used, avatar(0)));

        // 02 Discovery
        let discovery_tracks = dedupe_selection(&seeded_shuffle(discovery.clone(), seed("mix02:discovery")), 14);
        mixes.push(mix_selection(discovery_tracks, &mut used, avatar(1)));

        // 03 Replay
        let mut replay_items: Vec<serde_json::Value> = replay_ranked.clone();
        replay_items.extend(fav.clone());
        let replay_seeded = dedupe_selection(&replay_items, 14);
        let replay_tracks = if replay_seeded.len() >= 8 {
            replay_seeded.clone()
        } else {
            let mut items = replay_seeded.clone();
            items.extend(seeded_shuffle(all_curated.clone(), seed("mix03:fill")));
            dedupe_selection(&items, 14)
        };
        mixes.push(mix_selection(replay_tracks, &mut used, avatar(2)));

        // 04 Chill
        let mut chill_items: Vec<serde_json::Value> = Vec::new();
        chill_items.extend(seeded_shuffle(chill_user.clone(), seed("mix04:user")).into_iter().take(6));
        let chill_pool = if chill_curated.is_empty() { all_curated.clone() } else { chill_curated.clone() };
        chill_items.extend(seeded_shuffle(chill_pool, seed("mix04:pool")));
        mixes.push(mix_selection(dedupe_selection(&chill_items, 14), &mut used, avatar(3)));

        // 05 Energy
        let mut energy_items: Vec<serde_json::Value> = Vec::new();
        energy_items.extend(seeded_shuffle(energy_user.clone(), seed("mix05:user")).into_iter().take(6));
        let energy_pool = if energy_curated.is_empty() { all_curated.clone() } else { energy_curated.clone() };
        energy_items.extend(seeded_shuffle(energy_pool, seed("mix05:pool")));
        mixes.push(mix_selection(dedupe_selection(&energy_items, 14), &mut used, avatar(4)));

        // 06 Asia & Global
        let weekly_global: Vec<serde_json::Value> = curated_flat(&curated_by_category, &["vpop", "kpop", "jpop", "usuk"])
            .into_iter()
            .filter(is_music_only)
            .collect();
        let global_pool = if weekly_global.len() >= 8 { dedupe_selection(&weekly_global, 60) } else { all_curated.clone() };
        let global_tracks = dedupe_selection(&seeded_shuffle(global_pool, seed("mix06:global")), 14);
        mixes.push(mix_selection(global_tracks, &mut used, avatar(5)));

        // 07 Late night
        let late_cats: Vec<serde_json::Value> = curated_flat(
            &curated_by_category,
            &["nightdrive", "working", "cortisol", "lofi"],
        )
        .into_iter()
        .filter(is_music_only)
        .collect();
        let mut late_items: Vec<serde_json::Value> = Vec::new();
        let late_user: Vec<serde_json::Value> = fav.iter().chain(history.iter()).cloned().collect();
        late_items.extend(seeded_shuffle(late_user, seed("mix07:user")).into_iter().take(5));
        let late_pool = if late_cats.len() >= 6 { late_cats } else { all_curated.clone() };
        late_items.extend(seeded_shuffle(late_pool, seed("mix07:pool")));
        mixes.push(mix_selection(dedupe_selection(&late_items, 14), &mut used, avatar(6)));
    }

    serde_json::json!({ "mixes": mixes })
}
// ---------------------------------------------------------------------------
// Music catalog filtering (artists / albums / tracks) — same relation rules as
// the JS helpers, executed natively so typing in the search box stays smooth.
// ---------------------------------------------------------------------------

fn catalog_lower(value: Option<&serde_json::Value>) -> String {
    value
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .trim()
        .to_lowercase()
}

fn catalog_track_belongs_to_artist(track: &serde_json::Value, artist: &serde_json::Value) -> bool {
    let track_artist_id = track.get("artist_id").and_then(|v| v.as_str()).unwrap_or("");
    let artist_id = artist.get("id").and_then(|v| v.as_str()).unwrap_or("");
    if !track_artist_id.is_empty() && track_artist_id == artist_id {
        return true;
    }
    let track_created_by = track.get("created_by").and_then(|v| v.as_str()).unwrap_or("");
    let artist_user_id = artist.get("user_id").and_then(|v| v.as_str()).unwrap_or("");
    if !track_created_by.is_empty() && track_created_by == artist_user_id {
        return true;
    }
    let track_artist = catalog_lower(track.get("artist"));
    let stage_name = catalog_lower(artist.get("stage_name"));
    !track_artist.is_empty() && track_artist == stage_name
}

fn catalog_track_belongs_to_album(track: &serde_json::Value, album: &serde_json::Value) -> bool {
    let track_album_id = track.get("album_id").and_then(|v| v.as_str()).unwrap_or("");
    if !track_album_id.is_empty() {
        return track_album_id == album.get("id").and_then(|v| v.as_str()).unwrap_or("");
    }
    catalog_lower(track.get("album")) == catalog_lower(album.get("title"))
        && !catalog_lower(track.get("album")).is_empty()
        && catalog_lower(track.get("artist")) == catalog_lower(album.get("artist"))
}

fn catalog_album_belongs_to_artist(
    album: &serde_json::Value,
    artist: &serde_json::Value,
    tracks: &[serde_json::Value],
) -> bool {
    let album_artist_id = album.get("artist_id").and_then(|v| v.as_str()).unwrap_or("");
    let artist_id = artist.get("id").and_then(|v| v.as_str()).unwrap_or("");
    if !album_artist_id.is_empty() && album_artist_id == artist_id {
        return true;
    }
    let album_artist = catalog_lower(album.get("artist"));
    let stage_name = catalog_lower(artist.get("stage_name"));
    if !album_artist.is_empty() && album_artist == stage_name {
        return true;
    }
    let album_id = album.get("id").and_then(|v| v.as_str()).unwrap_or("");
    tracks.iter().any(|track| {
        track.get("album_id").and_then(|v| v.as_str()).unwrap_or("") == album_id
            && catalog_track_belongs_to_artist(track, artist)
    })
}

fn catalog_text_contains(value: &str, query: &str) -> bool {
    query.is_empty() || value.to_lowercase().contains(query)
}

/// Filters the Spytify catalog (artists/albums/tracks) in one native pass.
#[tauri::command]
fn filter_catalog(
    artists: Vec<serde_json::Value>,
    albums: Vec<serde_json::Value>,
    tracks: Vec<serde_json::Value>,
    query: String,
    active_artist: Option<serde_json::Value>,
    selected_artist: Option<serde_json::Value>,
    selected_album: Option<serde_json::Value>,
) -> serde_json::Value {
    let selected_artist = selected_artist.filter(|a| !a.is_null());
    let selected_album = selected_album.filter(|a| !a.is_null());
    let q = query.trim().to_lowercase();
    let active = active_artist.filter(|a| !a.is_null());

    let filtered_tracks: Vec<serde_json::Value> = tracks
        .iter()
        .filter(|track| {
            if let Some(artist) = &active {
                if !catalog_track_belongs_to_artist(track, artist) {
                    return false;
                }
            }
            if q.is_empty() {
                return true;
            }
            let haystack = format!(
                "{} {} {}",
                catalog_lower(track.get("title")),
                catalog_lower(track.get("artist")),
                catalog_lower(track.get("album"))
            );
            haystack.contains(&q)
        })
        .cloned()
        .collect();

    let filtered_albums: Vec<serde_json::Value> = albums
        .iter()
        .filter(|album| {
            if !artists
                .iter()
                .any(|artist| catalog_album_belongs_to_artist(album, artist, &tracks))
            {
                return false;
            }
            if let Some(artist) = &active {
                if !catalog_album_belongs_to_artist(album, artist, &tracks) {
                    return false;
                }
            }
            if q.is_empty() {
                return true;
            }
            let haystack = format!("{} {}", catalog_lower(album.get("title")), catalog_lower(album.get("artist")));
            if haystack.contains(&q) {
                return true;
            }
            tracks.iter().any(|track| {
                catalog_track_belongs_to_album(track, album)
                    && catalog_text_contains(
                        &format!(
                            "{} {} {}",
                            catalog_lower(track.get("title")),
                            catalog_lower(track.get("artist")),
                            catalog_lower(track.get("album"))
                        ),
                        &q,
                    )
            })
        })
        .cloned()
        .collect();

    let filtered_artists: Vec<serde_json::Value> = artists
        .iter()
        .filter(|artist| {
            if q.is_empty() {
                return true;
            }
            let haystack = format!("{} {}", catalog_lower(artist.get("stage_name")), catalog_lower(artist.get("bio")));
            if haystack.contains(&q) {
                return true;
            }
            if albums.iter().any(|album| {
                catalog_album_belongs_to_artist(album, artist, &tracks)
                    && format!("{} {}", catalog_lower(album.get("title")), catalog_lower(album.get("artist")))
                        .contains(&q)
            }) {
                return true;
            }
            tracks.iter().any(|track| {
                catalog_track_belongs_to_artist(track, artist)
                    && format!(
                        "{} {} {}",
                        catalog_lower(track.get("title")),
                        catalog_lower(track.get("artist")),
                        catalog_lower(track.get("album"))
                    )
                    .contains(&q)
            })
        })
        .cloned()
        .collect();

    let catalog_sort_by_track_no = |mut list: Vec<serde_json::Value>| {
        list.sort_by_key(|track| track.get("track_no").and_then(|v| v.as_i64()).unwrap_or(0));
        list
    };

    let selected_artist_albums: Vec<serde_json::Value> = match &selected_artist {
        Some(artist) => albums
            .iter()
            .filter(|album| catalog_album_belongs_to_artist(album, artist, &tracks))
            .cloned()
            .collect(),
        None => Vec::new(),
    };

    let selected_artist_tracks: Vec<serde_json::Value> = match &selected_artist {
        Some(artist) => tracks
            .iter()
            .filter(|track| catalog_track_belongs_to_artist(track, artist))
            .cloned()
            .collect(),
        None => Vec::new(),
    };

    let orphan_artist_tracks: Vec<serde_json::Value> = match &active {
        Some(artist) => catalog_sort_by_track_no(
            tracks
                .iter()
                .filter(|track| catalog_track_belongs_to_artist(track, artist))
                .filter(|track| {
                    !filtered_albums
                        .iter()
                        .any(|album| catalog_track_belongs_to_album(track, album))
                })
                .cloned()
                .collect(),
        ),
        None => Vec::new(),
    };

    let selected_album_tracks: Vec<serde_json::Value> = match &selected_album {
        Some(album) => catalog_sort_by_track_no(
            tracks
                .iter()
                .filter(|track| catalog_track_belongs_to_album(track, album))
                .cloned()
                .collect(),
        ),
        None => Vec::new(),
    };

    serde_json::json!({
        "artists": filtered_artists,
        "albums": filtered_albums,
        "tracks": filtered_tracks,
        "selectedArtistAlbums": selected_artist_albums,
        "selectedArtistTracks": selected_artist_tracks,
        "orphanArtistTracks": orphan_artist_tracks,
        "selectedAlbumTracks": selected_album_tracks,
    })
}

/// Opens a directory through the OS only after validating that the path exists
/// and really points to a directory (never a binary/executable file).
#[tauri::command]
fn open_allowed_directory(app: tauri::AppHandle, path: String) -> Result<(), String> {
    let trimmed = path.trim();
    if trimmed.is_empty() || trimmed.len() > 4096 {
        return Err("Đường dẫn không hợp lệ.".to_string());
    }
    let candidate = std::path::PathBuf::from(trimmed);
    let canonical = candidate
        .canonicalize()
        .map_err(|_| "Thư mục không tồn tại.".to_string())?;
    if !canonical.is_dir() {
        return Err("Đường dẫn không phải là thư mục.".to_string());
    }
    use tauri_plugin_opener::OpenerExt;
    app.opener()
        .open_path(canonical.to_string_lossy().to_string(), None::<&str>)
        .map_err(|e| e.to_string())
}

// ---------------------------------------------------------------------------
// Encrypted key/value store for auth sessions (DPAPI on Windows).
// Keeps Supabase refresh/access tokens out of plaintext localStorage.
// ---------------------------------------------------------------------------

fn secure_store_file() -> std::path::PathBuf {
    snutify_appdata_dir().join("secure-store.json")
}

fn read_secure_store() -> serde_json::Map<String, serde_json::Value> {
    std::fs::read_to_string(secure_store_file())
        .ok()
        .and_then(|raw| serde_json::from_str::<serde_json::Value>(&raw).ok())
        .and_then(|value| value.as_object().cloned())
        .unwrap_or_default()
}

fn write_secure_store(map: &serde_json::Map<String, serde_json::Value>) {
    let path = secure_store_file();
    if let Some(parent) = path.parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    let tmp = path.with_extension("json.tmp");
    if std::fs::write(&tmp, serde_json::Value::Object(map.clone()).to_string()).is_ok() {
        let _ = std::fs::rename(&tmp, &path);
    }
}

fn validate_secure_store_key(key: &str) -> Result<(), String> {
    if key.is_empty() || key.len() > 256 || key.chars().any(|c| c.is_control()) {
        return Err("Khoá lưu trữ không hợp lệ.".to_string());
    }
    Ok(())
}

#[tauri::command]
fn secure_store_set(key: String, value: String) -> Result<(), String> {
    validate_secure_store_key(&key)?;
    if value.len() > 512 * 1024 {
        return Err("Giá trị lưu trữ quá lớn.".to_string());
    }
    let mut map = read_secure_store();
    map.insert(key, serde_json::Value::String(crate::db::encrypt_secure_value(&value)));
    write_secure_store(&map);
    Ok(())
}

#[tauri::command]
fn secure_store_get(key: String) -> Result<Option<String>, String> {
    validate_secure_store_key(&key)?;
    let map = read_secure_store();
    let Some(stored) = map.get(&key).and_then(|v| v.as_str()) else {
        return Ok(None);
    };
    Ok(crate::db::decrypt_secure_value(stored))
}

#[tauri::command]
fn secure_store_remove(key: String) -> Result<(), String> {
    validate_secure_store_key(&key)?;
    let mut map = read_secure_store();
    if map.remove(&key).is_some() {
        write_secure_store(&map);
    }
    Ok(())
}

// ---------------------------------------------------------------------------
// Frontend error log: keeps a short local history of React error-boundary
// crashes so users can report the exact message without DevTools.
// ---------------------------------------------------------------------------

const FRONTEND_ERROR_LOG_MAX_BYTES: u64 = 512 * 1024;

fn frontend_error_log_file() -> std::path::PathBuf {
    snutify_appdata_dir().join("frontend-errors.log")
}

fn truncate_for_log(value: &str, max_chars: usize) -> String {
    value.chars().take(max_chars).collect()
}

#[tauri::command]
fn log_frontend_error(message: String, detail: String) -> Result<(), String> {
    let path = frontend_error_log_file();
    if let Some(parent) = path.parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    if let Ok(metadata) = std::fs::metadata(&path) {
        if metadata.len() > FRONTEND_ERROR_LOG_MAX_BYTES {
            let _ = std::fs::rename(&path, path.with_extension("log.old"));
        }
    }
    let entry = serde_json::json!({
        "timestamp": std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_millis())
            .unwrap_or(0),
        "appVersion": env!("CARGO_PKG_VERSION"),
        "message": truncate_for_log(&message, 4_000),
        "detail": truncate_for_log(&detail, 16_000),
    });
    let mut file = std::fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(&path)
        .map_err(|e| e.to_string())?;
    use std::io::Write;
    writeln!(file, "{entry}").map_err(|e| e.to_string())
}
pub fn run() {
    // AppImage ships its own WebKitGTK build. On some X11 setups (older Mesa,
    // NVIDIA proprietary drivers) the bundled WebKit's DMA-BUF renderer draws
    // one frame and then freezes, leaving the app stuck on the splash screen.
    // Tauri's Linux graphics guide recommends disabling the DMA-BUF renderer;
    // this now applies to EVERY Linux package (AppImage, .deb, portable tar)
    // because they all share the same WebKitGTK build. An explicit user override
    // (WEBKIT_DISABLE_DMABUF_RENDERER=0 or 1) always wins.
    #[cfg(target_os = "linux")]
    {
        if std::env::var_os("WEBKIT_DISABLE_DMABUF_RENDERER").is_none() {
            std::env::set_var("WEBKIT_DISABLE_DMABUF_RENDERER", "1");
        }
    }

    #[cfg(target_os = "windows")]
    {
        // Fix Windows WebView2 screen/window capture quadrant clipping & high-DPI scaling bug (capturing top-left 1/4 with rest black)
        let mut combined = webview_base_args().to_string();
        if !combined.contains("AllowWgcWindowCapturer") {
            combined.push(' ');
            combined.push_str("--enable-features=AllowWgcWindowCapturer,AllowWgcDesktopCapturer");
        }
        // Honour the in-app "Hardware acceleration" toggle (read before the
        // WebView2 environment is created).
        if !is_gpu_acceleration_enabled() && !combined.contains("--disable-gpu ") {
            combined.push(' ');
            combined.push_str(gpu_accel_disable_args());
        }
        std::env::set_var("WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS", combined);
    }

    let audio_manager = AudioPlayerManager::new();
    let db_manager = DatabaseManager::new().expect("Failed to initialize SQLite database");
    let rust_ui_engine = RustUiEngine::new();

    tauri::Builder::default()
        .manage(audio_manager)
        .manage(db_manager)
        .manage(rust_ui_engine)
        .manage(oauth::OAuthCallbackState::default())
        .manage(PendingDeepLinkState(Mutex::new(None)))
        .plugin(tauri_plugin_opener::init())
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_single_instance::init(|app, args, _cwd| {
            let deep_link = extract_deep_link_arg(args.iter().skip(1));
            if let Some(ref url) = deep_link {
                if let Ok(mut pending) = app.state::<PendingDeepLinkState>().0.lock() {
                    *pending = Some(url.clone());
                }
            }
            if let Some(window) = app.get_webview_window("main") {
                refresh_efficiency_mode(app);
                let _ = window.show();
                let _ = window.unminimize();
                let _ = window.set_focus();
                let _ = window.emit("app-window-state", "normal");
                if let Some(url) = deep_link {
                    let _ = window.emit("spytify-deep-link", url);
                }
            }
        }))
        .setup(|app| {
    // The main window is created here (instead of tauri.conf) so the WebView2
    // arguments can follow the in-app Hardware acceleration toggle.
    let main_window_args = compute_webview_args();
    let _main_window = tauri::WebviewWindowBuilder::new(app, "main", tauri::WebviewUrl::default())
      .title("Spytify")
      .inner_size(1280.0, 820.0)
      .min_inner_size(1040.0, 640.0)
      .decorations(false)
      .background_color(tauri::window::Color(6, 6, 8, 255))
      .theme(Some(tauri::Theme::Dark))
      .additional_browser_args(&main_window_args)
      .build()
      .expect("failed to create main window");
            register_spytify_url_protocol();
            if let Some(url) = extract_deep_link_arg(std::env::args().skip(1)) {
                if let Ok(mut pending) = app.state::<PendingDeepLinkState>().0.lock() {
                    *pending = Some(url);
                }
            }
            // Start authenticated audio CORS streaming proxy & register default downloads directory
            proxy::register_allowed_audio_root(downloader::Downloader::get_default_download_dir());
            proxy::start_audio_proxy();

            if let Some(window) = app.get_webview_window("main") {
                let _ = window.set_background_color(Some(tauri::window::Color(6, 6, 8, 255)));
                let _ = window.show();
                let _ = window.unminimize();
                let _ = window.set_focus();
            }

            // Setup System Tray
            let show_i = MenuItem::with_id(app, "show", "Hiện Spytify", true, None::<&str>)?;
            let toggle_play_i = MenuItem::with_id(app, "toggle_play", "Tạm dừng / Phát tiếp", true, None::<&str>)?;
            let prev_i = MenuItem::with_id(app, "prev", "Bài trước đó", true, None::<&str>)?;
            let next_i = MenuItem::with_id(app, "next", "Bài tiếp theo", true, None::<&str>)?;
            let quit_i = MenuItem::with_id(app, "quit", "Thoát ứng dụng", true, None::<&str>)?;
            let menu = Menu::with_items(app, &[&show_i, &toggle_play_i, &prev_i, &next_i, &quit_i])?;

            let mut builder = TrayIconBuilder::with_id("main-tray")
                .menu(&menu)
                .show_menu_on_left_click(false)
                .tooltip("Spytify - Spy Music")
                .on_menu_event(|app, event| {
                    match event.id.as_ref() {
                        "show" => {
                            if let Some(window) = app.get_webview_window("main") {
                                refresh_efficiency_mode(app);
                                let _ = window.show();
                                let _ = window.unminimize();
                                let _ = window.set_focus();
                                let _ = window.emit("app-window-state", "normal");
                            }
                        }
                        "toggle_play" => {
                            let _ = app.emit("tray-toggle-play", ());
                        }
                        "prev" => {
                            let _ = app.emit("tray-prev-track", ());
                        }
                        "next" => {
                            let _ = app.emit("tray-next-track", ());
                        }
                        "quit" => {
                            let _ = app.emit("app-close-requested", ());
                            if !IS_EXITING.swap(true, Ordering::SeqCst) {
                                let app_handle = app.clone();
                                tauri::async_runtime::spawn(async move {
                                    tokio::time::sleep(tokio::time::Duration::from_millis(400)).await;
                                    app_handle.exit(0);
                                });
                            }
                        }
                        _ => {}
                    }
                })
                .on_tray_icon_event(|tray, event| {
                    if let TrayIconEvent::Click {
                        button: MouseButton::Left,
                        button_state: MouseButtonState::Up,
                        ..
                    } = event
                    {
                        let app = tray.app_handle();
                        if let Some(window) = app.get_webview_window("main") {
                            refresh_efficiency_mode(app);
                            let _ = window.show();
                            let _ = window.unminimize();
                            let _ = window.set_focus();
                            let _ = window.emit("app-window-state", "normal");
                        }
                    }
                });

            if let Some(icon) = app.default_window_icon() {
                builder = builder.icon(icon.clone());
            }

            builder.build(app)?;

            Ok(())
        })
        .on_window_event(|window, event| {
            match event {
                WindowEvent::CloseRequested { api, .. } => {
                    if CLOSE_TO_TRAY.load(Ordering::SeqCst) {
                        api.prevent_close();
                        let _ = window.hide();
                        let _ = window.emit("app-window-state", "hidden");
                        trim_process_memory();
                        refresh_efficiency_mode(window.app_handle());
                    } else {
                        let _ = window.emit("app-close-requested", ());
                        api.prevent_close();
                        if !IS_EXITING.swap(true, Ordering::SeqCst) {
                            tauri::async_runtime::spawn(async move {
                                tokio::time::sleep(tokio::time::Duration::from_millis(400)).await;
                                std::process::exit(0);
                            });
                        }
                    }
                }
                WindowEvent::Resized(_) => {
                    if let Ok(true) = window.is_minimized() {
                        let _ = window.emit("app-window-state", "minimized");
                        trim_process_memory();
                        refresh_efficiency_mode(window.app_handle());
                    } else {
                        refresh_efficiency_mode(window.app_handle());
                        let _ = window.emit("app-window-state", "normal");
                    }
                }
                WindowEvent::Focused(_focused) => {
                    refresh_efficiency_mode(window.app_handle());
                }
                _ => {}
            }
        })
        .invoke_handler(tauri::generate_handler![
            probe_audio_duration,
            dedupe_tracks,
            dedupe_search_results,
            matches_artist_list,
            build_mix_pools,
            process_image,
            pick_best_youtube_match,
            filter_relevant_candidates,
            sort_messages,
            merge_messages,
            build_artist_previews,
            seeded_shuffle,
            split_member_sections,
            merge_read_states,
            find_advanced_read_targets,
            compute_recap,
            compact_message_cache,
            sanitize_cloud_server,
            decode_message_envelope,
            sanitize_cloud_message_row_native,
            sanitize_realtime_community_message,
            parse_lrc,
            score_related_tracks,
            build_mix_plan,
            filter_catalog,
            open_allowed_directory,
            secure_store_set,
            secure_store_get,
            secure_store_remove,
            log_frontend_error,
            get_gpu_acceleration_pref,
            set_gpu_acceleration_pref,
            restart_app,
            compress_image,
            set_close_to_tray,
            get_close_to_tray,
            set_tray_tooltip,
            discord_rpc_update,
            discord_rpc_clear,
            consume_pending_deep_link,
            set_mini_player_mode,
            open_mini_player_window,
            close_mini_player_window,
            exit_app,
            scan_music_folder,
            scan_music_files,
            get_default_music_directories,
            play_track,
            play_track_verified,
            pause_track,
            resume_track,
            stop_track,
            set_volume,
            seek_track,
            get_playback_status,
            search_online,
            get_search_suggestions,
            get_related_tracks,
            get_trending_hits,
            get_trending_keywords,
            get_artist_album_mix,
            auth_register,
            auth_login,
            auth_google_login,
            auth_start_google_oauth,
            oauth_prepare_callback_server,
            oauth_wait_for_callback,
            auth_get_current_user,
            auth_get_saved_accounts,
            auth_update_avatar,
            auth_update_password,
            auth_delete_user,
            auth_import_user,
            auth_get_recoverable_password,
            auth_setup_username_and_password,
            auth_link_google_to_user,
            auth_hash_password,
            auth_get_credentials,
            auth_verify_password,
            auth_verify_password_hash,
            auth_set_two_factor,
            auth_set_two_factor_scope,
            auth_get_user_2fa,
            auth_check_2fa_by_identifier,
            save_text_file,
            read_text_file,
            db_get_favorites,
            db_toggle_favorite,
            db_add_favorite,
            db_add_history,
            db_get_history,
            db_get_stats,
            ai_train_model,
            ai_recommend_tracks,
            ai_smart_dj_next,
            get_default_download_directory,
            download_track,
            transcode_catalog_upload,
            extract_audio_cover_data_url,
            rename_local_track,
            trim_memory,
            set_efficiency_mode,
            set_performance_mode,
            fetch_artist_portrait,
            resolve_track_artwork,
            get_lan_stream_info,
            resolve_youtube_music_stream,
            fetch_youtube_channel_videos,
            fetch_youtube_channel_live,
            fetch_youtube_channel_avatar,
            check_youtube_embeddable,
            import_external_playlist,
            resolve_audius_stream,
            rust_ui_get_snapshot,
            rust_ui_switch_tab,
            rust_ui_filter,
            rust_ui_search_online,
            rust_ui_play_index,
            rust_ui_toggle_play,
            rust_ui_next,
            rust_ui_prev,
            rust_ui_set_volume,
            rust_ui_seek,
            rust_ui_toggle_favorite,
            rust_ui_sort,
            rust_sort_tracks,
            rust_filter_tracks,
            rust_dedup_tracks,
            check_for_updates,
            download_and_install_update,
            sign_client_attestation,
            get_launch_on_startup,
            set_launch_on_startup,
            db_save_chat_image,
            db_get_chat_image,
            db_save_server_chat_message,
            db_get_server_chat_messages,
            db_delete_server_chat_message,
            db_delete_channel_messages,
            db_delete_server_messages,
            db_purge_expired_server_messages,
            hide_screen_share_notification,
            clear_app_cache
        ])
        .run(tauri::generate_context!())
        .expect("error while running soundify application");
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn test_resolve_stream() {
        let res = sources::youtube::resolve_youtube_music_stream("5qm8PH4xAss", "Midsummer Madness", "88rising").await;
        println!("Resolve stream result: {:?}", res);
    }

    #[test]
    fn hmac_sha256_matches_rfc_vector() {
        // RFC 4231 Test Case 2
        let sig = hmac_sha256_hex(b"Jefe", b"what do ya want for nothing?");
        assert_eq!(
            sig,
            "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843"
        );
    }

    #[test]
    fn parse_sha256sums_matches_exact_filename() {
        let sample = "\
            0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef  Spytify_1.3.9_x64-setup.exe\n\
            fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210 *Spytify_1.3.9_universal.dmg\n";
        assert_eq!(
            parse_sha256sums_for_file(sample, "Spytify_1.3.9_x64-setup.exe").as_deref(),
            Some("0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef")
        );
        assert_eq!(
            parse_sha256sums_for_file(sample, "Spytify_1.3.9_universal.dmg").as_deref(),
            Some("fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210")
        );
        assert_eq!(parse_sha256sums_for_file(sample, "Other.exe"), None);
    }

    #[test]
    fn json_file_path_validator_blocks_non_json_and_traversal() {
        assert!(validate_json_file_path(r"C:\Users\scout\backup.json").is_ok());
        assert!(validate_json_file_path(r"C:\Users\scout\backup.JSON").is_ok());
        assert!(validate_json_file_path(r"C:\Users\scout\secrets.env").is_err());
        assert!(validate_json_file_path(r"C:\Users\scout\..\other\backup.json").is_err());
        assert!(validate_json_file_path(r"\\evil\share\backup.json").is_err());
        assert!(validate_json_file_path("").is_err());
    }
}

#[cfg(test)]
mod native_core_tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn iso_roundtrip_matches_javascript() {
        assert_eq!(format_iso_ms(0), "");
        let iso = "2026-12-13T21:16:47.000Z";
        let ms = parse_epoch_ms(Some(iso));
        assert!(ms > 0);
        assert_eq!(format_iso_ms(ms), iso);
    }

    #[test]
    fn epoch_seconds_and_ms_are_handled() {
        let ms = parse_epoch_ms(Some("1700000000"));
        assert_eq!(ms, 1_700_000_000_000);
        let ms2 = parse_epoch_ms(Some("1700000000123"));
        assert_eq!(ms2, 1_700_000_000_123);
    }

    #[test]
    fn merge_read_states_never_regresses() {
        let local = json!({
            "dmReadAt": { "a": "2026-01-01T10:00:00.000Z", "b": "2026-01-02T10:00:00.000Z" },
            "channelReadAt": { "c": "2026-01-01T00:00:00.000Z" },
            "updatedAt": "2026-01-01T00:00:00.000Z"
        });
        let remote = json!({
            "dmReadAt": { "a": "2026-01-03T10:00:00.000Z" },
            "channelReadAt": { "d": "2026-01-04T00:00:00.000Z" },
            "updatedAt": "2026-01-05T00:00:00.000Z"
        });
        let merged = merge_read_states(local, remote);
        assert_eq!(
            merged["dmReadAt"]["a"].as_str().unwrap(),
            "2026-01-03T10:00:00.000Z"
        );
        assert_eq!(
            merged["dmReadAt"]["b"].as_str().unwrap(),
            "2026-01-02T10:00:00.000Z"
        );
        assert_eq!(
            merged["channelReadAt"]["d"].as_str().unwrap(),
            "2026-01-04T00:00:00.000Z"
        );
        assert_eq!(
            merged["updatedAt"].as_str().unwrap(),
            "2026-01-05T00:00:00.000Z"
        );
    }
    #[test]
    fn related_scoring_prefers_same_artist() {
        let target = json!({ "title": "Song A", "artist": "Artist A", "path_or_url": "yt_abc123", "id": "id1", "duration_secs": 200 });
        let candidates = vec![
            json!({ "title": "Other Song", "artist": "Different", "url_or_id": "yt_b", "duration_secs": 200, "source": "youtube" }),
            json!({ "title": "Song B", "artist": "Artist A", "url_or_id": "yt_c", "duration_secs": 210, "source": "youtube" }),
            json!({ "title": "walking tour vlog", "artist": "Nobody", "url_or_id": "yt_d", "duration_secs": 300, "source": "youtube" }),
            json!({ "title": "Short Clip", "artist": "Artist A", "url_or_id": "yt_e", "duration_secs": 30, "source": "youtube" }),
        ];
        let ordered = score_related_tracks(
            target,
            candidates,
            Vec::new(),
            vec!["walking tour".to_string()],
            Vec::new(),
            Vec::new(),
            vec!["official".to_string()],
            Vec::new(),
            "khám phá".to_string(),
            false,
            false,
        );
        assert_eq!(ordered.len(), 2);
        assert_eq!(ordered[0]["title"], "Song B");
        assert_eq!(ordered[1]["title"], "Other Song");
    }


    #[test]
    fn lrc_parser_sorts_and_skips_empty() {
        let lrc = "[00:12.50] second line\n[00:05.00] first line\n[01:02] minute line\nnot a lyric\n[00:03.00]   ";
        let lines = parse_lrc(lrc.to_string());
        let times: Vec<f64> = lines.iter().map(|l| l["time"].as_f64().unwrap()).collect();
        assert_eq!(times.len(), 3);
        assert!(times[0] < times[1] && times[1] < times[2]);
        assert_eq!(lines[0]["text"], "first line");
        assert_eq!(lines[1]["time"].as_f64().unwrap(), 12.5);
        assert_eq!(lines[2]["time"].as_f64().unwrap(), 62.0);
    }


    #[test]
    fn realtime_message_requires_id_and_normalizes() {
        assert!(sanitize_realtime_community_message(json!(null)).is_none());
        assert!(sanitize_realtime_community_message(json!({ "content": "x" })).is_none());
        assert!(sanitize_realtime_community_message(json!({ "id": "   " })).is_none());

        let payload = json!({
            "id": "m9",
            "server_id": "s1",
            "channel_id": "c1",
            "user_id": "u1",
            "username": "Alice",
            "content": "hey",
            "avatar": "javascript:alert(1)",
            "image_url": "data:text/html;base64,xx",
            "pinned": true,
            "pinned_by": "mod1",
            "created_at": "2026-01-02T03:04:05.000Z"
        });
        let out = sanitize_realtime_community_message(payload).expect("valid payload");
        assert_eq!(out["id"], "m9");
        assert_eq!(out["username"], "Alice");
        assert_eq!(out["display_name"], "Alice");
        assert!(out["avatar"].is_null());
        assert!(out.get("image_url").is_none());
        assert_eq!(out["content"], "hey");
        assert_eq!(out["pinned"], true);
        assert_eq!(out["pinned_by"], "mod1");
        assert_eq!(out["edited"], false);
        assert_eq!(out["created_at"], "2026-01-02T03:04:05.000Z");
    }


    #[test]
    fn cloud_message_row_sanitizes_fields() {
        let row = json!({
            "id": "m1",
            "room_id": "dm_1__2",
            "sender_id": "u1",
            "sender_username": "",
            "sender_display_name": "",
            "content": "hello",
            "track_embed": { "title": "No path" },
            "image_url": "javascript:alert(1)",
            "created_at": "2026-01-01T00:00:00.000Z"
        });
        let out = sanitize_cloud_message_row_native(row);
        assert_eq!(out["id"], "m1");
        assert_eq!(out["sender_username"], "operative");
        assert_eq!(out["sender_display_name"], "Operative");
        assert_eq!(out["content"], "hello");
        assert!(out["track_embed"].is_null());
        assert!(out["image_url"].is_null());
        assert_eq!(out["pinned"], false);
        assert_eq!(out["edited"], false);
        assert_eq!(out["created_at"], "2026-01-01T00:00:00.000Z");

        let v2 = json!({
            "content": "old",
            "reply_to": { "id": "m0", "display_name": "Zed", "content_preview": "prev" },
            "reactions": { "🔥": ["u1"] },
            "edit_history": [{ "content": "older", "edited_at": "2026-01-01T00:00:00.000Z" }]
        });
        let envelope = format!("{}{}", "\u{1f}spytify-msg-v2:", v2.to_string());
        let row2 = json!({
            "id": "m2",
            "room_id": "dm_1__2",
            "sender_id": "u1",
            "sender_username": "alice",
            "content": envelope,
            "image_url": "https://cdn.example/x.png"
        });
        let out2 = sanitize_cloud_message_row_native(row2);
        assert_eq!(out2["sender_username"], "alice");
        assert_eq!(out2["content"], "old");
        assert_eq!(out2["reply_to"]["id"], "m0");
        assert_eq!(out2["reactions"]["🔥"], json!(["u1"]));
        assert_eq!(out2["edited"], true);
        assert_eq!(out2["image_url"], "https://cdn.example/x.png");
    }


    #[test]
    fn envelope_decodes_v2_and_legacy() {
        // Plain text passes through.
        let plain = decode_message_envelope("hello".to_string(), None);
        assert_eq!(plain["content"], "hello");
        assert!(plain["file_attachment"].is_null());

        // v2 envelope with reactions/reply/pinned/edit history.
        let payload = json!({
            "content": "hi there",
            "reactions": { "🔥": ["u1", "u1", "u2"], "bad emoji": ["u3"] },
            "reply_to": { "id": "m1", "display_name": "A", "content_preview": "prev" },
            "pinned": true,
            "pinned_by": "u9",
            "pinned_at": "2026-01-01T00:00:00.000Z",
            "edit_history": [{ "content": "old", "edited_at": "2026-01-01T00:00:00.000Z" }]
        });
        let encoded = format!("{}{}", "\u{1f}spytify-msg-v2:", payload.to_string());
        let decoded = decode_message_envelope(encoded, None);
        assert_eq!(decoded["content"], "hi there");
        assert_eq!(decoded["pinned"], true);
        assert_eq!(decoded["pinned_by"], "u9");
        assert_eq!(decoded["reactions"]["🔥"], json!(["u1", "u2"]));
        assert_eq!(decoded["reply_to"]["id"], "m1");
        assert_eq!(decoded["edit_history"].as_array().unwrap().len(), 1);

        // Legacy file envelope.
        let file_payload = json!({
            "content": "file here",
            "file_attachment": {
                "name": "a.txt",
                "mime_type": "text/plain",
                "storage_path": "p/a.txt",
                "size": 12,
                "url": "https://cdn.example/a.txt"
            }
        });
        let encoded_file = format!("{}{}", "\u{1f}spytify-file-v1:", file_payload.to_string());
        let decoded_file = decode_message_envelope(encoded_file, None);
        assert_eq!(decoded_file["content"], "file here");
        assert_eq!(decoded_file["file_attachment"]["name"], "a.txt");
        assert_eq!(decoded_file["file_attachment"]["url"], "https://cdn.example/a.txt");

        // Malformed v2 payload falls back to raw text.
        let broken = format!("{}{}", "\u{1f}spytify-msg-v2:", "{not json");
        let decoded_broken = decode_message_envelope(broken.clone(), None);
        assert_eq!(decoded_broken["content"], broken);
    }


    #[test]
    fn sanitize_cloud_server_rejects_invalid_and_normalizes() {
        assert!(sanitize_cloud_server(json!(null)).is_none());
        assert!(sanitize_cloud_server(json!({ "id": "", "name": "x" })).is_none());
        assert!(sanitize_cloud_server(json!({ "id": "s1" })).is_none());

        let raw = json!({
            "id": " s1 ",
            "name": " Server One ",
            "icon": "javascript:alert(1)",
            "banner": "javascript:alert(1)",
            "member_ids": ["u1", "u1", "  ", 3, "u2"],
            "channels": [
                { "id": "c1", "name": "general", "type": "voice" },
                { "id": "c2", "name": "random", "type": "weird" },
                { "name": "missing-id" }
            ]
        });
        let out = sanitize_cloud_server(raw).expect("valid server");
        assert_eq!(out["id"], "s1");
        assert_eq!(out["name"], "Server One");
        assert!(out.get("banner").is_none());
        assert_eq!(out["member_ids"], json!(["u1", "u2"]));
        assert_eq!(out["channels"][0]["type"], "voice");
        assert_eq!(out["channels"][1]["type"], "text");
        assert_eq!(out["channels"].as_array().unwrap().len(), 2);
    }


    #[test]
    fn compact_cache_keeps_newest_per_server() {
        let heavy = format!("data:image/png;base64,{}", "A".repeat(5000));
        let messages = vec![
            json!({ "id": "1", "server_id": "s1", "image_url": heavy.clone() }),
            json!({ "id": "2", "server_id": "s1", "image_url": "https://x/y.png" }),
            json!({ "id": "3", "server_id": "s1" }),
            json!({ "id": "4", "server_id": "s2", "avatar": heavy.clone() }),
            json!({ "id": "5", "server_id": "s2", "file_attachment": { "url": heavy.clone() } }),
        ];
        let compact = compact_message_cache(messages, 2);
        // Newest 2 per server are kept (ids 3,2 for s1 and 5,4 for s2 -> output order 2,3,4,5).
        let ids: Vec<&str> = compact.iter().map(|m| m["id"].as_str().unwrap()).collect();
        assert_eq!(ids, vec!["2", "3", "4", "5"]);
        // Heavy data URLs are stripped from the compacted rows.
        assert!(compact[2]["avatar"].is_null());
        assert!(compact[3]["file_attachment"].is_null());
        // Normal https URLs survive.
        assert_eq!(compact[0]["image_url"].as_str().unwrap(), "https://x/y.png");
    }



    #[test]
    fn advanced_read_targets_only_lists_newer_keys() {
        let prev = json!({ "a": "2026-01-01T00:00:00.000Z", "b": "2026-01-02T00:00:00.000Z" });
        let next = json!({ "a": "2026-01-02T00:00:00.000Z", "b": "2026-01-02T00:00:00.000Z", "c": "2026-01-03T00:00:00.000Z" });
        let advanced = find_advanced_read_targets(prev, next);
        assert_eq!(advanced, vec!["a".to_string(), "c".to_string()]);
    }

    #[test]
    fn seeded_shuffle_is_deterministic() {
        let items: Vec<serde_json::Value> = (0..12).map(|i| json!(i)).collect();
        let first = seeded_shuffle(items.clone(), "2026-W51".to_string());
        let second = seeded_shuffle(items.clone(), "2026-W51".to_string());
        assert_eq!(first, second);
        let other = seeded_shuffle(items.clone(), "2026-W52".to_string());
        assert_ne!(first, other);
        let mut sorted: Vec<i64> = first.iter().map(|v| v.as_i64().unwrap()).collect();
        sorted.sort();
        assert_eq!(sorted, (0..12).collect::<Vec<i64>>());
    }

    #[test]
    fn recap_aggregates_history_like_javascript() {
        let history = vec![
            json!({ "track_id": "t1", "track_title": "Song A", "artist": "Artist A", "duration_secs": 200, "listened_at": "2026-05-01T21:30:00.000Z" }),
            json!({ "track_id": "t1", "track_title": "Song A", "artist": "Artist A", "duration_secs": 200, "listened_at": "2026-05-01T22:30:00.000Z" }),
            json!({ "track_id": "t2", "track_title": "Song B", "artist": "Artist B", "duration_secs": 100, "listened_at": "2026-05-01T09:00:00.000Z" }),
        ];
        let recap = compute_recap(history, 3, None, 0, 0, 0, Some(2026), 0);
        assert_eq!(recap["year"].as_i64().unwrap(), 2026);
        assert_eq!(recap["totalPlays"].as_i64().unwrap(), 3);
        assert_eq!(recap["topTracks"][0]["id"].as_str().unwrap(), "t1");
        assert_eq!(recap["topTracks"][0]["plays"].as_i64().unwrap(), 2);
        assert_eq!(recap["topArtists"][0]["name"].as_str().unwrap(), "Artist A");
        assert_eq!(recap["topArtists"][0]["plays"].as_i64().unwrap(), 2);
        // JS picks the earliest hour when counts tie (strict `>` comparison).
        assert_eq!(recap["peakHour"].as_i64().unwrap(), 9);
        assert_eq!(recap["vibeKey"].as_str().unwrap(), "early_bird");
        assert!(recap["estimatedMinutes"].as_i64().unwrap() > 0);
    }

    #[test]
    fn mix_filter_keeps_songs_and_drops_live_streams() {
        // Regular songs (YouTube/SoundCloud/local) stay in the mix pools.
        assert!(is_music_only(&json!({
            "title": "Die With A Smile", "artist": "Lady Gaga", "album": "Single",
            "duration_secs": 252, "source": "youtube"
        })));
        assert!(is_music_only(&json!({
            "title": "Lofi Chill Beat", "artist": "Artist", "album": "Study",
            "duration_secs": 180, "source": "soundcloud"
        })));
        // A recorded live session is still a regular song.
        assert!(is_music_only(&json!({
            "title": "Song (Live at Wembley)", "artist": "Band", "album": "Live at Wembley",
            "duration_secs": 300, "source": "youtube"
        })));
        // Live broadcasts, 24/7 radio, podcasts and full albums are excluded.
        assert!(!is_music_only(&json!({
            "title": "lofi hip hop radio 📚 beats to relax/study to [LIVE 24/7]", "artist": "Lofi Girl",
            "album": "Lofi Girl 24/7 Live Radio", "duration_secs": 0, "source": "youtube"
        })));
        assert!(!is_music_only(&json!({
            "title": "Chillhop Radio - jazzy & lofi hip hop beats 🐾 [LIVE 24/7]", "artist": "Chillhop Music",
            "album": "Chillhop 24/7 Live Radio", "duration_secs": 3600, "source": "youtube"
        })));
        assert!(!is_music_only(&json!({
            "title": "Live Stream Session", "artist": "DJ", "album": "Live",
            "duration_secs": 5200, "source": "youtube"
        })));
        assert!(!is_music_only(&json!({
            "title": "Some Podcast Episode", "artist": "Host", "album": "Show",
            "duration_secs": 2400, "source": "youtube"
        })));
        assert!(!is_music_only(&json!({
            "title": "Song A", "artist": "Artist A", "album": "Album",
            "duration_secs": 200, "source": "youtube", "is_live": true
        })));
        // Missing duration without live clues is treated as a live/unknown stream.
        assert!(!is_music_only(&json!({
            "title": "Unknown Broadcast", "artist": "Someone", "album": "",
            "duration_secs": 0, "source": "youtube"
        })));
    }
}
