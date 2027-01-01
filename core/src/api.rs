use crate::announcements::{self, AnnouncementPlanDto};
use crate::audio_engine::{self, PlaybackSnapshot};
use crate::backend_api::{self, CloudLibrarySyncDto, LiveKitJoinInfoDto};
use crate::catalog::{self, CatalogOverviewDto};
use crate::charts;
use crate::clipboard_image;
use crate::cloud_auth::{self, AccountLookupDto, AuthSessionDto};
use crate::device_info::{self, DeviceInfoDto};
use crate::discord_rpc;
use crate::discovery;
use crate::library_db::{self, AlbumSummary, LibraryDb, VesperPinDto};
use crate::livekit_auth;
use crate::local_store;
use crate::lyrics::{self, LyricsDataDto};
use crate::models::{SearchResultItem, TrackItem};
use crate::offline_dl;
use crate::performance::{self, PerformanceMode};
use crate::playback_extras::{self, EqPresetDto, RecapSummaryDto};
use crate::playback_tracker::{PlaybackEventDto, SleepModeDto};
use crate::playlist_import::{self, ExternalPlaylistResult};
use crate::r2_storage::{self, R2UploadResultDto};
use crate::remote_server::{self, RemoteServerInfoDto};
use crate::screen_capture::{self, ScreenShareSourceDto};
use crate::security;
use crate::settings_store::{self, AppSettingsDto};
use crate::song_match;
use crate::frb_generated::StreamSink;
use crate::sources::{self, youtube_captions::CaptionCueDto, youtube_video::YoutubeVideoStreamsDto};
use crate::spyjam::{self, SpyJamChannelDto, SpyJamMessageDto, SpyJamServerDto};
use crate::presence_identity::PresenceOwner;
use crate::totp;
use crate::tray_menu::{self, TrayCoverDto, TrayEventDto, TrayMenuStateDto};
use crate::theme_schedule::{self, ThemePlanDto};
use crate::updater::{self, ReleaseInfoDto};
use crate::vesper_taste::{self, VesperTasteDto};

#[derive(Debug, Clone)]
pub struct CoreInfo {
    pub version: String,
    pub platform: String,
    pub dpapi_available: bool,
    pub reference_version: String,
}

#[derive(Debug, Clone)]
pub struct PerformanceProfileDto {
    pub mode: String,
    pub visualizer_fps: u32,
    pub timeline_fps: u32,
    pub christmas_fps: u32,
    pub low_power_effects: bool,
}

#[derive(Debug, Clone)]
pub struct ClientAttestation {
    pub timestamp: String,
    pub signature: String,
}

pub fn core_info() -> CoreInfo {
    CoreInfo {
        version: env!("CARGO_PKG_VERSION").to_string(),
        platform: std::env::consts::OS.to_string(),
        dpapi_available: security::dpapi_available(),
        reference_version: "1.5.8".to_string(),
    }
}

/// Details of this device for bug reports.
pub fn device_info() -> DeviceInfoDto {
    device_info::read()
}

pub fn get_performance_profile(mode: String) -> PerformanceProfileDto {
    let resolved = performance::profile_for(PerformanceMode::normalize_or_medium(&mode));
    PerformanceProfileDto {
        mode: resolved.mode.as_str().to_string(),
        visualizer_fps: resolved.visualizer_fps,
        timeline_fps: resolved.timeline_fps,
        christmas_fps: resolved.christmas_fps,
        low_power_effects: resolved.low_power_effects,
    }
}

pub fn secure_store_set(key: String, value: String) -> Result<(), String> {
    security::secure_store_set(&key, &value)
}

pub fn secure_store_get(key: String) -> Result<Option<String>, String> {
    security::secure_store_get(&key)
}

pub fn secure_store_remove(key: String) -> Result<(), String> {
    security::secure_store_remove(&key)
}

pub fn sign_client_attestation(method: String, path: String) -> Option<ClientAttestation> {
    let (timestamp, signature) =
        security::sign_client_attestation_with_secret(&method, &path, None, None)?;
    Some(ClientAttestation {
        timestamp,
        signature,
    })
}

pub fn validate_spytify_token(token: String, expected_user_id: Option<String>) -> bool {
    security::is_spytify_api_token_valid(&token, 60, expected_user_id.as_deref())
}

pub fn is_safe_external_url(url: String, allow_http: bool) -> bool {
    security::is_safe_external_url(&url, allow_http)
}

pub async fn search_tracks(
    query: String,
    source_filter: String,
) -> Result<Vec<SearchResultItem>, String> {
    sources::search_all_sources(&query, &source_filter).await
}

pub fn audio_play_local(path: String, title: String, artist: String) -> Result<(), String> {
    audio_engine::global_audio().play_local(path, title, artist)
}

pub fn audio_play_track(track: TrackItem) -> Result<(), String> {
    audio_engine::global_audio().play_track(track)
}

pub fn audio_set_queue_and_play(
    tracks: Vec<TrackItem>,
    start_index: u32,
) -> Result<PlaybackSnapshot, String> {
    audio_engine::global_audio().set_queue_and_play(tracks, start_index as usize)
}

pub fn audio_next_track() -> Result<PlaybackSnapshot, String> {
    audio_engine::global_audio().next_track()
}

pub fn audio_prev_track() -> Result<PlaybackSnapshot, String> {
    audio_engine::global_audio().prev_track()
}

pub fn audio_seek(position_secs: u64) -> PlaybackSnapshot {
    audio_engine::global_audio().seek(position_secs)
}

pub fn audio_toggle_pause() -> PlaybackSnapshot {
    audio_engine::global_audio().toggle_pause()
}

pub fn audio_stop() -> PlaybackSnapshot {
    audio_engine::global_audio().stop()
}

pub fn audio_set_volume(volume: f32) -> PlaybackSnapshot {
    audio_engine::global_audio().set_volume(volume)
}

pub fn audio_set_speed(speed: f32) -> PlaybackSnapshot {
    audio_engine::global_audio().set_speed(speed)
}

pub fn audio_set_crossfade(secs: u32) {
    audio_engine::global_audio().set_crossfade_secs(secs)
}

pub fn audio_set_quick_eq(
    enabled: bool,
    bass_db: f32,
    mid_db: f32,
    treble_db: f32,
) -> PlaybackSnapshot {
    audio_engine::global_audio().set_quick_eq(enabled, bass_db, mid_db, treble_db)
}

pub fn audio_set_eq_band(index: u32, gain_db: f32) -> PlaybackSnapshot {
    audio_engine::global_audio().set_eq_band(index as usize, gain_db)
}

pub fn audio_set_eq_10_bands(
    enabled: bool,
    gains: Vec<f32>,
    vocal_cut: bool,
) -> PlaybackSnapshot {
    audio_engine::global_audio().set_eq_10_bands(enabled, &gains, vocal_cut)
}

pub fn audio_set_preamp_and_3d(preamp_db: f32, spatial_3d: bool) -> PlaybackSnapshot {
    audio_engine::global_audio().set_preamp_and_3d(preamp_db, spatial_3d)
}

pub fn audio_get_queue() -> Vec<TrackItem> {
    audio_engine::global_audio().get_queue()
}

pub fn audio_remove_from_queue(index: u32) -> PlaybackSnapshot {
  audio_engine::global_audio().remove_from_queue(index as usize)
}

pub fn audio_append_to_queue(track: TrackItem) -> PlaybackSnapshot {
  audio_engine::global_audio().append_to_queue(track)
}

pub fn audio_move_queue_item(from_index: u32, to_index: u32) -> PlaybackSnapshot {
  audio_engine::global_audio().move_queue_item(from_index as usize, to_index as usize)
}

pub fn audio_cycle_repeat_mode() -> PlaybackSnapshot {
    audio_engine::global_audio().cycle_repeat_mode()
}

pub fn audio_toggle_shuffle() -> PlaybackSnapshot {
    audio_engine::global_audio().toggle_shuffle()
}

pub fn get_eq_presets() -> Vec<EqPresetDto> {
    playback_extras::eq_presets()
}

pub fn get_spytify_recap(utc_offset_minutes: i32) -> Result<RecapSummaryDto, String> {
    playback_extras::compute_recap_from_db(utc_offset_minutes)
}

pub fn parse_sleep_minutes(hours: u32, minutes: u32) -> Option<u64> {
    playback_extras::parse_custom_sleep_minutes(hours, minutes)
}

pub fn audio_reset_eq() -> PlaybackSnapshot {
    audio_engine::global_audio().reset_eq()
}

pub fn audio_snapshot() -> PlaybackSnapshot {
    audio_engine::global_audio().snapshot()
}

/// Báo cho giao diện mỗi khi trạng thái phát thay đổi, kèm nhịp vị trí khi đang phát.
pub fn playback_events(sink: StreamSink<PlaybackEventDto>) {
    audio_engine::global_audio()
        .tracker()
        .listen(move |event| sink.add(event).is_ok());
}

/// Có dùng được menu khay hệ thống tự vẽ hay không, không thì dùng menu của Windows.
pub fn tray_menu_available() -> bool {
    tray_menu::available()
}

/// Mở menu khay hệ thống cạnh con trỏ. Luồng sự kiện kết thúc khi menu đóng.
pub fn tray_menu_open(state: TrayMenuStateDto, sink: StreamSink<TrayEventDto>) {
    tray_menu::open(state, sink);
}

pub fn tray_menu_update(state: TrayMenuStateDto) {
    tray_menu::update(state);
}

pub fn tray_menu_set_cover(cover: Option<TrayCoverDto>) {
    tray_menu::set_cover(cover);
}

pub fn playback_set_visible(visible: bool) {
    audio_engine::global_audio().tracker().set_visible(visible);
}

pub fn playback_set_sleep(mode: SleepModeDto, minutes: u32) {
    audio_engine::global_audio().tracker().set_sleep(mode, minutes);
}

/// Phổ âm lúc này. Gọi đồng bộ vì hình sóng đọc ở mỗi khung hình.
#[flutter_rust_bridge::frb(sync)]
pub fn audio_spectrum() -> Vec<f32> {
    audio_engine::global_audio().spectrum()
}

pub async fn youtube_video_streams(video_id: String) -> Result<YoutubeVideoStreamsDto, String> {
    sources::youtube_video::resolve_streams(&video_id).await
}

pub async fn youtube_mp4_url(video_id: String, max_height: u32) -> Result<String, String> {
    sources::youtube_video::resolve_mp4_url(&video_id, max_height).await
}

/// Phụ đề của video, rỗng khi video không có phụ đề.
pub async fn youtube_captions(video_id: String) -> Result<Vec<CaptionCueDto>, String> {
    sources::youtube_captions::load_captions(&video_id).await
}

pub async fn youtube_download_mp4(
    video_id: String,
    title: String,
    max_height: u32,
    target_dir: Option<String>,
) -> Result<String, String> {
    sources::youtube_video::download_mp4(&video_id, &title, max_height, target_dir.as_deref()).await
}

pub fn library_scan_folder(dir_path: String) -> Result<Vec<TrackItem>, String> {
    library_db::scan_local_folder(&dir_path)
}

pub fn library_toggle_favorite(track: TrackItem) -> Result<bool, String> {
    LibraryDb::open_default()?.toggle_favorite(&crate::cloud_auth::library_owner(), &track)
}

pub fn library_get_favorites() -> Result<Vec<TrackItem>, String> {
    LibraryDb::open_default()?.get_favorites(&crate::cloud_auth::library_owner())
}

pub fn library_record_history(track: TrackItem) -> Result<(), String> {
    LibraryDb::open_default()?.record_history(&track)
}

pub fn library_get_history(limit: u32) -> Result<Vec<TrackItem>, String> {
    LibraryDb::open_default()?.get_history(limit as usize)
}

pub fn discord_update_presence(
    client_id: String,
    details: String,
    state: String,
    large_text: String,
    is_playing: bool,
    elapsed_secs: u64,
    remaining_secs: Option<u64>,
) -> Result<(), String> {
    discord_rpc::update_presence_blocking(
        &client_id,
        &details,
        &state,
        &large_text,
        is_playing,
        elapsed_secs,
        remaining_secs,
    )
}

pub fn discord_clear_presence() {
    discord_rpc::clear_presence_blocking();
}

pub fn library_album_create(name: String) -> Result<AlbumSummary, String> {
    LibraryDb::open_default()?.album_create(&crate::cloud_auth::library_owner(), &name)
}

pub fn library_album_delete(album_id: String) -> Result<(), String> {
  LibraryDb::open_default()?.album_delete(&crate::cloud_auth::library_owner(), &album_id)
}

pub fn library_album_set_cover(
  album_id: String,
  cover_art: Option<String>,
) -> Result<AlbumSummary, String> {
  LibraryDb::open_default()?.album_set_cover(&album_id, cover_art)
}

pub fn library_album_update(
    album_id: String,
    name: String,
    description: String,
) -> Result<AlbumSummary, String> {
    LibraryDb::open_default()?.album_update(&album_id, &name, &description)
}

/// Album trong Thư viện, không gồm playlist ghim của Vesper.
pub fn library_album_list() -> Result<Vec<AlbumSummary>, String> {
    let mut albums = LibraryDb::open_default()?.album_list(&crate::cloud_auth::library_owner())?;
    albums.retain(|a| !library_db::is_vesper_pin(&a.id));
    Ok(albums)
}

pub fn library_vesper_pins() -> Result<Vec<VesperPinDto>, String> {
    LibraryDb::open_default()?.vesper_pins(&crate::cloud_auth::library_owner())
}

pub fn library_vesper_pin(title: String, tracks: Vec<TrackItem>) -> Result<(), String> {
    LibraryDb::open_default()?.vesper_pin(&crate::cloud_auth::library_owner(), &title, &tracks)
}

pub fn library_vesper_unpin(title: String) -> Result<(), String> {
    LibraryDb::open_default()?.vesper_unpin(&crate::cloud_auth::library_owner(), &title)
}

/// Gu nhạc và album để gửi cho Vesper, xem `vesper_taste`. Không chặn giao diện.
pub fn library_vesper_taste(recent: Vec<TrackItem>, said: String) -> Result<VesperTasteDto, String> {
    vesper_taste::taste(&LibraryDb::open_default()?, &crate::cloud_auth::library_owner(), &recent, &said)
}

pub fn library_album_add_track(album_id: String, track: TrackItem) -> Result<bool, String> {
    LibraryDb::open_default()?.album_add_track_checked(&album_id, &track)
}

pub fn library_album_remove_track(album_id: String, track_id: String) -> Result<(), String> {
    LibraryDb::open_default()?.album_remove_track(&album_id, &track_id)
}

pub fn library_album_get_tracks(album_id: String) -> Result<Vec<TrackItem>, String> {
    LibraryDb::open_default()?.album_get_tracks(&album_id)
}

pub async fn import_external_playlist(url: String) -> Result<ExternalPlaylistResult, String> {
    playlist_import::import_external_playlist(&url).await
}

pub async fn search_albums(query: String) -> Result<crate::artist_albums::AlbumSearchDto, String> {
    crate::artist_albums::search_albums(&query).await
}

pub async fn artist_albums(
    artist_id: String,
) -> Result<crate::artist_albums::ArtistAlbumsDto, String> {
    crate::artist_albums::artist_albums(&artist_id).await
}

#[flutter_rust_bridge::frb(sync)]
pub fn artist_listeners(names: Vec<String>) -> Vec<u32> {
    crate::artist_albums::artist_listeners(&names)
}

/// Dữ liệu JSON nhỏ của app, xem `local_store`.
#[flutter_rust_bridge::frb(sync)]
pub fn local_data_load(name: String) -> Result<Option<String>, String> {
    local_store::load(&name)
}

pub fn local_data_save(name: String, json: String) -> Result<(), String> {
    local_store::save(&name, &json)
}

/// Khóa chung cho mọi bản tải lên của một bài.
#[flutter_rust_bridge::frb(sync)]
pub fn song_key(title: String, artist: String) -> String {
    song_match::song_key(&title, &artist)
}

/// Khóa so tên bài, bỏ phần mô tả bản ghi.
#[flutter_rust_bridge::frb(sync)]
pub fn title_key(title: String) -> String {
    song_match::title_key(&title)
}

#[flutter_rust_bridge::frb(sync)]
pub fn queue_from_search(track: TrackItem, results: Vec<TrackItem>) -> Vec<TrackItem> {
    discovery::queue_from_search(&track, results)
}

pub async fn related_tracks(seed: TrackItem, already: Vec<TrackItem>) -> Vec<TrackItem> {
    discovery::related_tracks(&seed, &already).await
}

pub async fn find_instrumental(
    title: String,
    artist: String,
    duration_secs: u64,
) -> Result<Option<SearchResultItem>, String> {
    discovery::find_instrumental(&title, &artist, duration_secs).await
}

#[flutter_rust_bridge::frb(sync)]
pub fn cached_artist_mix(artist: String, seeds: Vec<TrackItem>) -> Vec<TrackItem> {
    discovery::cached_artist_mix(&artist, seeds)
}

pub async fn artist_mix(artist: String, seeds: Vec<TrackItem>) -> Vec<TrackItem> {
    discovery::artist_mix(&artist, seeds).await
}

#[flutter_rust_bridge::frb(sync)]
pub fn cached_group_mix(artists: Vec<String>, seeds: Vec<TrackItem>) -> Vec<TrackItem> {
    discovery::cached_group_mix(&artists, seeds)
}

pub async fn group_mix(artists: Vec<String>, seeds: Vec<TrackItem>) -> Vec<TrackItem> {
    discovery::group_mix(&artists, seeds).await
}

pub async fn prepare_artist_mixes(library: Vec<TrackItem>) {
    discovery::prepare_artist_mixes(library).await
}

#[flutter_rust_bridge::frb(sync)]
pub fn clear_artist_mixes() {
    discovery::clear_artist_mixes()
}

pub async fn fetch_chart(mood: String) -> Vec<TrackItem> {
    charts::fetch_chart(&mood).await
}

pub async fn match_external_track(track: TrackItem) -> Option<TrackItem> {
    playlist_import::match_external_track(&track).await
}

pub async fn download_track_offline(
    track: TrackItem,
    target_dir: Option<String>,
    skip_duplicates: Option<bool>,
) -> Result<TrackItem, String> {
    offline_dl::download_track_offline(
        &track,
        target_dir.as_deref(),
        skip_duplicates.unwrap_or(true),
    )
    .await
}

pub fn download_queue_enqueue(track_ids: Vec<String>) {
    offline_dl::queue_enqueue(&track_ids);
}

pub fn download_queue_clear(track_ids: Vec<String>) {
    offline_dl::queue_clear(&track_ids);
}

pub fn download_queue_snapshot() -> Vec<offline_dl::DownloadTaskStatus> {
    offline_dl::queue_snapshot()
}

pub fn dm_list_contacts(owner: String) -> Result<Vec<String>, String> {
    library_db::LibraryDb::open_default()?.dm_list_contacts(&owner)
}

pub fn dm_record_contact(owner: String, display_name: String) -> Result<Vec<String>, String> {
    library_db::LibraryDb::open_default()?.dm_record_contact(&owner, &display_name)
}

/// Theme theo mùa nào đang mở, xem `theme_schedule`.
#[flutter_rust_bridge::frb(sync)]
pub fn theme_plan() -> ThemePlanDto {
    theme_schedule::current_plan()
}

/// Thông báo từ Admin đang cần hiện, xem `announcements`. `theme_schedule_refresh`
/// tải bản mới cho cả hai.
#[flutter_rust_bridge::frb(sync)]
pub fn announcement_plan() -> AnnouncementPlanDto {
    announcements::current_plan()
}

pub async fn theme_schedule_refresh() -> Result<(), String> {
    theme_schedule::refresh().await
}

pub async fn updater_check_for_update() -> Result<ReleaseInfoDto, String> {
    updater::check_for_update(env!("CARGO_PKG_VERSION"), false).await
}

/// Tải bộ cài và kiểm tra mã SHA-256, trả về đường dẫn file đã tải.
pub async fn updater_download_installer(installer_url: String) -> Result<String, String> {
    updater::download_installer(&installer_url).await
}
pub async fn updater_repair_app() -> Result<ReleaseInfoDto, String> {
    updater::check_for_update(env!("CARGO_PKG_VERSION"), true).await
}

pub fn auth_restore_session() -> AuthSessionDto {
    cloud_auth::restore_session()
}

pub async fn auth_sign_in(
    email: String,
    password: String,
    totp_code: Option<String>,
) -> Result<AuthSessionDto, String> {
    cloud_auth::sign_in_password(&email, &password, totp_code.as_deref()).await
}

pub async fn auth_sign_up(
    email: String,
    password: String,
    display_name: String,
) -> Result<AuthSessionDto, String> {
    cloud_auth::sign_up_password(&email, &password, &display_name).await
}

pub fn auth_sign_out() -> Result<AuthSessionDto, String> {
    cloud_auth::sign_out()
}

pub async fn auth_sync_favorites() -> Result<u32, String> {
    cloud_auth::sync_favorites_to_cloud().await
}

pub fn totp_generate_secret(account_label: String) -> (String, String) {
    let secret = totp::generate_totp_secret();
    let uri = totp::build_otpauth_uri(&account_label, &secret);
    (secret, uri)
}

/// Số ô mỗi cạnh của mã QR và các ô theo từng hàng, 1 là ô đen.
pub fn totp_qr_modules(uri: String) -> Result<(u32, Vec<u8>), String> {
    totp::qr_modules(&uri)
}

pub fn totp_verify_code(secret: String, code: String) -> bool {
    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);
    totp::verify_totp_code(&secret, &code, now)
}

pub fn livekit_create_token(
    api_key: String,
    api_secret: String,
    room: String,
    identity: String,
    display_name: String,
    ttl_secs: u64,
) -> Result<String, String> {
    livekit_auth::create_livekit_token(&api_key, &api_secret, &room, &identity, &display_name, ttl_secs)
}

pub fn spyjam_encode_envelope(
    body: String,
    reply_to_id: Option<String>,
    reply_preview: Option<String>,
    reactions: Vec<String>,
    shared_album_title: Option<String>,
    shared_album_count: u32,
) -> String {
    spyjam::encode_message_envelope_v2(
        &body,
        reply_to_id.as_deref(),
        reply_preview.as_deref(),
        &reactions,
        shared_album_title.as_deref(),
        shared_album_count,
    )
}

pub fn spyjam_decode_envelope(raw: String) -> SpyJamMessageDto {
    spyjam::decode_message_envelope_v2(&raw)
}

pub async fn spyjam_fetch_servers() -> Result<Vec<SpyJamServerDto>, String> {
    spyjam::fetch_spyjam_servers().await
}

pub async fn spyjam_fetch_channels(server_id: String) -> Result<Vec<SpyJamChannelDto>, String> {
    spyjam::fetch_spyjam_channels(&server_id).await
}

pub async fn spyjam_fetch_messages(channel_id: String) -> Result<Vec<SpyJamMessageDto>, String> {
    spyjam::fetch_spyjam_messages(&channel_id).await
}

pub async fn spyjam_send_message(
    channel_id: String,
    body: String,
    reply_to_id: Option<String>,
    reply_preview: Option<String>,
    shared_album_title: Option<String>,
    shared_album_count: u32,
    image_url: Option<String>,
    file_name: Option<String>,
    file_url: Option<String>,
) -> Result<SpyJamMessageDto, String> {
    spyjam::send_spyjam_message(
        &channel_id,
        &body,
        reply_to_id.as_deref(),
        reply_preview.as_deref(),
        shared_album_title.as_deref(),
        shared_album_count,
        image_url.as_deref(),
        file_name.as_deref(),
        file_url.as_deref(),
    )
    .await
}

pub async fn spyjam_edit_message(
    channel_id: String,
    message_id: String,
    body: String,
    edited_at: String,
) -> Result<(), String> {
    spyjam::edit_spyjam_message(&channel_id, &message_id, &body, &edited_at).await
}

pub async fn spyjam_delete_message(channel_id: String, message_id: String) -> Result<(), String> {
    spyjam::delete_spyjam_message(&channel_id, &message_id).await
}

pub async fn spyjam_pin_message(
    channel_id: String,
    message_id: String,
    pinned: bool,
) -> Result<(), String> {
    spyjam::pin_spyjam_message(&channel_id, &message_id, pinned).await
}

pub async fn fetch_track_lyrics(
    title: String,
    artist: String,
    duration_secs: Option<u64>,
) -> Result<LyricsDataDto, String> {
    lyrics::fetch_lyrics(&title, &artist, duration_secs).await
}

pub fn load_app_settings() -> AppSettingsDto {
    settings_store::load_settings()
}

pub fn save_app_settings(settings: AppSettingsDto) -> Result<(), String> {
    settings_store::save_settings(&settings)
}

pub async fn fetch_catalog_overview() -> CatalogOverviewDto {
    catalog::fetch_catalog_overview().await
}

pub fn remote_start(code: String) -> Result<RemoteServerInfoDto, String> {
    remote_server::start_remote_server(code)
}

pub fn remote_stop() -> Result<(), String> {
    remote_server::stop_remote_server()
}

pub fn remote_status() -> RemoteServerInfoDto {
    remote_server::remote_server_status()
}

pub async fn r2_upload_image(
    folder: String,
    scope: String,
    file_path: String,
) -> Result<R2UploadResultDto, String> {
    r2_storage::upload_image_to_r2(&folder, &scope, &file_path).await
}

/// Ảnh trong bộ nhớ tạm, đã lưu thành tệp. Không có ảnh thì trả về `None`.
pub fn clipboard_image_path() -> Option<String> {
    clipboard_image::image_path()
}

pub async fn r2_upload_file(
    scope: String,
    file_path: String,
) -> Result<R2UploadResultDto, String> {
    r2_storage::upload_file_to_r2(&scope, &file_path).await
}

pub async fn auth_sign_in_google() -> Result<AuthSessionDto, String> {
    cloud_auth::sign_in_with_google_oauth().await
}

pub async fn auth_complete_google_2fa(code: String) -> Result<AuthSessionDto, String> {
    cloud_auth::complete_google_two_factor(&code).await
}

#[flutter_rust_bridge::frb(sync)]
pub fn presence_public_key() -> String {
    crate::presence_identity::public_key()
}

#[flutter_rust_bridge::frb(sync)]
pub fn presence_sign(body: String) -> String {
    crate::presence_identity::sign_state(&body)
}

/// Chủ của một trạng thái trực tuyến, hoặc null khi chữ ký không đúng.
#[flutter_rust_bridge::frb(sync)]
pub fn presence_open(
    server_key: String,
    certificate: String,
    body: String,
    signature: String,
    now_ms: i64,
) -> Option<PresenceOwner> {
    crate::presence_identity::open_state(&server_key, &certificate, &body, &signature, now_ms)
}

pub async fn auth_send_otp(email: String, create_user: bool) -> Result<(), String> {
    cloud_auth::send_otp_email(&email, create_user).await
}

pub async fn auth_lookup_account(identifier: String) -> Result<AccountLookupDto, String> {
    cloud_auth::lookup_account(&identifier).await
}

pub async fn auth_reset_password_with_otp(
    email: String,
    otp_code: String,
    new_password: String,
    user_id: Option<String>,
) -> Result<(), String> {
    cloud_auth::reset_password_with_otp(&email, &otp_code, &new_password, user_id.as_deref()).await
}

pub async fn auth_reset_password_with_2fa(
    user_id: String,
    totp_code: String,
    new_password: String,
) -> Result<(), String> {
    cloud_auth::reset_password_with_2fa(&user_id, &totp_code, &new_password).await
}

pub async fn auth_change_password(
    current_password: String,
    new_password: String,
) -> Result<(), String> {
    cloud_auth::change_password_cloud(&current_password, &new_password).await
}

pub async fn auth_logout_all_devices() -> Result<(), String> {
    cloud_auth::logout_all_devices_cloud().await
}

pub async fn livekit_fetch_room_token(
    room_name: String,
    server_id: Option<String>,
    participant_name: String,
) -> Result<LiveKitJoinInfoDto, String> {
    backend_api::fetch_livekit_room_token(&room_name, server_id.as_deref(), &participant_name).await
}

pub async fn library_sync_cloud() -> Result<CloudLibrarySyncDto, String> {
    backend_api::sync_library_with_cloud().await
}

/// Chỉ đồng bộ album, chạy sau mỗi lần sửa album.
pub async fn library_sync_albums() -> Result<(), String> {
    crate::album_sync::sync_albums().await.map(|_| ())
}

pub async fn support_submit_ticket(
    email: String,
    category: String,
    title: String,
    description: String,
) -> Result<String, String> {
    backend_api::submit_support_ticket(&email, &category, &title, &description, "0.0.1").await
}

pub async fn admin_fetch_config_json() -> Result<String, String> {
    backend_api::fetch_admin_config_json().await
}

pub async fn cloud_signed_post(path: String, payload_json: String) -> Result<String, String> {
    backend_api::cloud_signed_post(path, payload_json).await
}

pub async fn supabase_get_profiles(query: String) -> Result<String, String> {
    backend_api::supabase_get_profiles(query).await
}

pub fn list_screen_share_sources() -> Vec<ScreenShareSourceDto> {
    screen_capture::list_screen_share_sources()
}

pub fn capture_screen_frame(
    max_width: u32,
    source_id: Option<String>,
) -> Result<Vec<u8>, String> {
    screen_capture::capture_screen_frame(max_width, source_id)
}
