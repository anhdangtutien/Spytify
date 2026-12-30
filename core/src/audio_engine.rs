use crate::i18n::tr;
use crate::tr_format;
use crate::audio_dsp::{EqDspParams, EqSpectrumSource};
use crate::models::{TrackItem, TrackSource};
use crate::playback_tracker::PlaybackTracker;
use crate::sources::hls::{fetch_part, OnlineAudio, Part};
use crate::sources;
use rodio::source::SeekError;
use rodio::{Decoder, OutputStream, OutputStreamHandle, Sink, Source};
use std::fs::File;
use std::io::{self, BufReader, Read, Seek, SeekFrom};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::mpsc::{
    channel, sync_channel, Receiver, RecvTimeoutError, Sender, TryRecvError,
};
use std::sync::{Arc, Condvar, Mutex, OnceLock};
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
use symphonia::core::audio::{SampleBuffer, SignalSpec};
use symphonia::core::codecs::{Decoder as SymphoniaDecoder, DecoderOptions, CODEC_TYPE_NULL};
use symphonia::core::errors::Error as SymphoniaError;
use symphonia::core::formats::{FormatOptions, FormatReader, SeekMode, SeekTo};
use symphonia::core::io::{MediaSource, MediaSourceStream};
use symphonia::core::meta::MetadataOptions;
use symphonia::core::probe::Hint;
use symphonia::core::units::TimeBase;

#[derive(Debug, Clone, PartialEq)]
pub struct PlaybackSnapshot {
    pub is_playing: bool,
    pub is_loading: bool,
    pub has_track: bool,
    pub track_id: String,
    pub title: String,
    pub artist: String,
    pub source: String,
    pub path: String,
    pub cover_art: Option<String>,
    pub position_sec: f64,
    pub duration_sec: u64,
    pub volume: f32,
    pub eq_enabled: bool,
    pub vocal_cut: bool,
    pub preamp_db: f32,
    pub spatial_3d: bool,
    /// 1.0 là tốc độ gốc. Đổi tốc độ thì cao độ đổi theo.
    pub speed: f32,
    pub eq_bands: Vec<f32>,
    pub bass_db: f32,
    pub mid_db: f32,
    pub treble_db: f32,
    pub repeat_mode: String,
    pub shuffle: bool,
    pub queue_len: u32,
    pub queue_index: u32,
    pub spectrum_levels: Vec<f32>,
    pub last_error: Option<String>,
    /// Nguồn đang phát thay khi nguồn gốc của bài không phát được.
    pub substitute_source: Option<String>,
}

impl Default for PlaybackSnapshot {
    fn default() -> Self {
        Self {
            is_playing: false,
            is_loading: false,
            has_track: false,
            track_id: String::new(),
            title: String::new(),
            artist: String::new(),
            source: String::new(),
            path: String::new(),
            cover_art: None,
            position_sec: 0.0,
            duration_sec: 0,
            volume: 0.8,
            eq_enabled: true,
            vocal_cut: false,
            preamp_db: 0.0,
            spatial_3d: false,
            speed: 1.0,
            eq_bands: vec![0.0; 10],
            bass_db: 0.0,
            mid_db: 0.0,
            treble_db: 0.0,
            repeat_mode: "all".to_string(),
            shuffle: false,
            queue_len: 0,
            queue_index: 0,
            spectrum_levels: vec![0.0; 24],
            last_error: None,
            substitute_source: None,
        }
    }
}

/// Nguồn âm thanh đã mở xong, sẵn sàng đưa vào Sink.
type BoxedSource = Box<dyn Source<Item = f32> + Send>;

/// Trả về cho lệnh phát đã bị một lệnh phát mới hơn thay thế.
const SUPERSEDED: &str = "__superseded__";

struct PreparedTrack {
    source: BoxedSource,
    duration_secs: u64,
    substitute_source: Option<TrackSource>,
    health: Option<Arc<StreamHealth>>,
    /// Đã tua sẵn tới giây này lúc mở.
    started_at: f64,
}

/// Tình trạng thật của nguồn nhạc, để phân biệt hết bài với đứt mạng giữa bài.
#[derive(Default)]
struct StreamHealth {
    broken: AtomicBool,
    position_ms: AtomicU64,
}

impl StreamHealth {
    fn position(&self) -> f64 {
        self.position_ms.load(Ordering::Relaxed) as f64 / 1000.0
    }

    fn set_position(&self, secs: f64) {
        self.position_ms.store((secs * 1000.0) as u64, Ordering::Relaxed);
    }
}

/// Nối lại bài bị đứt giữa chừng.
struct Recovery {
    attempts: usize,
    /// Đứt ở giây này của bài.
    at: f64,
    /// Lúc thử lần kế. `None` là đang mở, đã nối được hoặc đã thôi.
    retry: Option<Instant>,
}

/// Báo cho luồng đang mở nhạc biết kết quả còn cần hay không.
struct Wanted(Arc<AtomicBool>);

impl Drop for Wanted {
    fn drop(&mut self) {
        self.0.store(false, Ordering::SeqCst);
    }
}

/// Bài kế tiếp được mở trước để chuyển bài mượt không phải chờ mạng.
struct Prefetch {
    id: u64,
    current_id: String,
    current_removed: bool,
    next_index: usize,
    next_track: TrackItem,
    shuffle: bool,
    repeat_mode: String,
    wanted: Wanted,
    state: PrefetchState,
}

enum PrefetchState {
    Loading,
    Ready(PreparedTrack),
    Failed(Instant),
}

impl Prefetch {
    /// Hàng chờ có thể đổi sau khi đã mở trước, khi đó bản mở trước không còn đúng.
    fn matches(&self, queue: &QueueState, current_id: &str) -> bool {
        let id_at = |index: usize| queue.tracks.get(index).map(|t| t.id.as_str());
        self.current_id == current_id
            && self.current_removed == queue.current_removed
            && queue.matches_current(current_id)
            && id_at(self.next_index) == Some(self.next_track.id.as_str())
            && self.shuffle == queue.shuffle
            && self.repeat_mode == queue.repeat_mode
            && (queue.shuffle || queue.next_index(0) == Some(self.next_index))
    }

    fn is_for(&self, track: &TrackItem) -> bool {
        self.next_track.id == track.id
            && self.next_track.source == track.source
            && self.next_track.path_or_url == track.path_or_url
    }
}

/// Bài được bấm phát khi bản mở trước của nó còn đang tải dở.
struct Adopted {
    prefetch_id: u64,
    generation: u64,
    reply: Sender<Result<(), String>>,
    _wanted: Wanted,
}

enum AudioCommand {
    PlayTrack {
        track: TrackItem,
        reply: Sender<Result<(), String>>,
    },
    TrackPrepared {
        generation: u64,
        result: Result<PreparedTrack, String>,
        reply: Sender<Result<(), String>>,
    },
    PrefetchReady {
        id: u64,
        result: Result<PreparedTrack, String>,
    },
    TogglePause {
        reply: Sender<()>,
    },
    Stop {
        reply: Sender<()>,
    },
    SetVolume(f32),
    SetSpeed(f32),
    Seek(u64),
    TrackEnded {
        track_id: String,
    },
    SetCrossfadeSecs(u32),
}

pub struct AudioEngine {
    sender: Mutex<Sender<AudioCommand>>,
    status: Arc<Mutex<PlaybackSnapshot>>,
    eq_params: Arc<Mutex<EqDspParams>>,
    spectrum_24: Arc<Mutex<[f32; 24]>>,
    queue_state: Arc<Mutex<QueueState>>,
    tracker: Arc<PlaybackTracker>,
}

struct QueueState {
    tracks: Vec<TrackItem>,
    index: usize,
    repeat_mode: String,
    shuffle: bool,
    /// Bài phát ngẫu nhiên đã chọn và mở trước, để nút Bài sau dùng lại.
    upcoming: Option<(usize, String)>,
    /// Bài đang phát đã bị xóa khỏi hàng chờ; `index` đang trỏ tới bài kế tiếp.
    current_removed: bool,
    /// Bài đang phát bị xóa vốn là bài cuối (không còn bài nào phía sau).
    removed_was_last: bool,
}

impl QueueState {
    fn matches_current(&self, current_id: &str) -> bool {
        self.current_removed
            || self
                .tracks
                .get(self.index)
                .is_some_and(|t| t.id == current_id)
    }

    fn next_index(&self, seed: u64) -> Option<usize> {
        if self.tracks.is_empty() {
            return None;
        }
        if self.current_removed {
            if self.shuffle {
                return Some((seed % self.tracks.len() as u64) as usize);
            }
            if self.removed_was_last {
                return (self.repeat_mode == "all").then_some(0);
            }
            return (self.index < self.tracks.len()).then_some(self.index);
        }
        next_auto_index(
            self.tracks.len(),
            self.index,
            &self.repeat_mode,
            self.shuffle,
            seed,
        )
    }

    fn take_upcoming(&mut self) -> Option<usize> {
        let (index, id) = self.upcoming.take()?;
        let still_there = self.tracks.get(index).is_some_and(|t| t.id == id);
        (still_there && (self.current_removed || index != self.index)).then_some(index)
    }
}

struct FadeState {
    old_sink: Sink,
    started: Instant,
    duration_secs: f64,
}

fn compose_snapshot(
    status: &Mutex<PlaybackSnapshot>,
    queue_state: &Mutex<QueueState>,
    eq_params: &Mutex<EqDspParams>,
    spectrum_24: &Mutex<[f32; 24]>,
) -> PlaybackSnapshot {
    let mut snap = status.lock().map(|g| g.clone()).unwrap_or_default();
    if let Ok(q) = queue_state.lock() {
        snap.queue_len = q.tracks.len() as u32;
        snap.queue_index = q.index as u32;
        snap.repeat_mode = q.repeat_mode.clone();
        snap.shuffle = q.shuffle;
    }
    if let Ok(eq) = eq_params.lock() {
        snap.eq_enabled = eq.enabled;
        snap.vocal_cut = eq.vocal_cut;
        snap.preamp_db = eq.preamp_db;
        snap.spatial_3d = eq.spatial_3d;
        snap.eq_bands = eq.gains.to_vec();
        snap.bass_db = (eq.gains[0] + eq.gains[1] + eq.gains[2]) / 3.0;
        snap.mid_db = (eq.gains[3] + eq.gains[4] + eq.gains[5] + eq.gains[6]) / 4.0;
        snap.treble_db = (eq.gains[7] + eq.gains[8] + eq.gains[9]) / 3.0;
    }
    if snap.is_playing {
        if let Ok(bins) = spectrum_24.lock() {
            snap.spectrum_levels = bins.to_vec();
        }
    } else {
        snap.spectrum_levels = vec![0.0; 24];
    }
    snap
}

fn random_seed() -> u64 {
    static COUNTER: AtomicU64 = AtomicU64::new(1);
    let n = COUNTER.fetch_add(1, Ordering::Relaxed);
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.subsec_nanos() as u64)
        .unwrap_or(0);
    nanos ^ n.wrapping_mul(0x9E37_79B9_7F4A_7C15)
}

fn next_auto_index(
    len: usize,
    index: usize,
    repeat_mode: &str,
    shuffle: bool,
    seed: u64,
) -> Option<usize> {
    if len == 0 || index >= len {
        return None;
    }
    if repeat_mode == "one" {
        return Some(index);
    }
    if shuffle && len > 1 {
        let step = 1 + (seed % (len as u64 - 1)) as usize;
        return Some((index + step) % len);
    }
    if index + 1 < len {
        Some(index + 1)
    } else if repeat_mode == "all" {
        Some(0)
    } else {
        None
    }
}

fn normalize_local_path(raw: &str) -> String {
    let trimmed = raw.trim().trim_matches('"');
    if let Some(rest) = trimmed.strip_prefix("file:///") {
        // On Windows file:///C:/foo -> C:/foo; keep leading slash for Unix paths.
        if rest.len() >= 2 && rest.as_bytes()[1] == b':' {
            return rest.to_string();
        }
        return format!("/{rest}");
    }
    if let Some(rest) = trimmed.strip_prefix("file://") {
        return rest.to_string();
    }
    trimmed.to_string()
}

/// Mở nguồn nhạc (mạng hoặc file). Có thể mất nhiều giây nên không gọi trong luồng âm thanh.
fn prepare_track(
    track: &TrackItem,
    eq_params: &Arc<Mutex<EqDspParams>>,
    spectrum_24: &Arc<Mutex<[f32; 24]>>,
) -> Result<PreparedTrack, String> {
    if track.source == TrackSource::Local {
        let clean_path = normalize_local_path(&track.path_or_url);
        let ext_hint = std::path::Path::new(&clean_path)
            .extension()
            .and_then(|e| e.to_str())
            .map(|e| e.to_ascii_lowercase());
        let file = File::open(&clean_path)
            .map_err(|e| tr_format!("Không mở được file: {e}", "Couldn't open the file: {e}"))?;
        if let Ok(source) = SymphoniaStreamSource::new_from_media_source(
            Box::new(file),
            ext_hint.as_deref(),
        ) {
            let decoded_dur = source.total_duration().map(|d| d.as_secs()).unwrap_or(0);
            let dur = if decoded_dur > 0 {
                decoded_dur
            } else {
                probe_local_duration(&clean_path)
                    .filter(|d| *d > 0)
                    .unwrap_or(track.duration_secs)
            };
            let health = Some(Arc::clone(&source.health));
            let buffered = BufferedPcmSource::new(source);
            let wrapped = EqSpectrumSource::new(
                buffered,
                Arc::clone(eq_params),
                Arc::clone(spectrum_24),
            );
            return Ok(PreparedTrack {
                source: Box::new(wrapped),
                duration_secs: dur,
                substitute_source: None,
                health,
                started_at: 0.0,
            });
        }
        let fallback_file = File::open(&clean_path)
            .map_err(|e| tr_format!("Không mở được file: {e}", "Couldn't open the file: {e}"))?;
        let source = Decoder::new(BufReader::new(fallback_file))
            .map_err(|e| tr_format!("Không giải mã được audio: {e}", "Couldn't decode the audio: {e}"))?;
        let dur = probe_local_duration(&clean_path)
            .filter(|d| *d > 0)
            .unwrap_or(track.duration_secs);
        let buffered = BufferedPcmSource::new(source.convert_samples::<f32>());
        let wrapped = EqSpectrumSource::new(
            buffered,
            Arc::clone(eq_params),
            Arc::clone(spectrum_24),
        );
        Ok(PreparedTrack {
            source: Box::new(wrapped),
            duration_secs: dur,
            substitute_source: None,
            health: None,
            started_at: 0.0,
        })
    } else {
        let (reader, dur) = AudioEngine::open_online_audio_stream(track)?;
        let ext_hint = if track.source == TrackSource::YouTube {
            Some("m4a")
        } else {
            None
        };
        let source = SymphoniaStreamSource::new(reader, ext_hint)
            .map_err(|e| tr_format!("Không giải mã được stream: {e}", "Couldn't decode the stream: {e}"))?;
        let decoded_dur = source.total_duration().map(|d| d.as_secs()).unwrap_or(0);
        let health = Some(Arc::clone(&source.health));
        let buffered = BufferedPcmSource::new(source);
        let wrapped = EqSpectrumSource::new(
            buffered,
            Arc::clone(eq_params),
            Arc::clone(spectrum_24),
        );
        Ok(PreparedTrack {
            source: Box::new(wrapped),
            duration_secs: dur.max(decoded_dur),
            substitute_source: None,
            health,
            started_at: 0.0,
        })
    }
}

/// Mở nguồn nhạc trên luồng riêng. Nguồn trên mạng lỗi thì thử lại một lần, vẫn lỗi thì
/// tìm cùng bài đó ở nguồn khác. `start_at` khác 0 thì tua sẵn tới giây đó.
fn spawn_prepare(
    track: TrackItem,
    start_at: f64,
    eq_params: &Arc<Mutex<EqDspParams>>,
    spectrum_24: &Arc<Mutex<[f32; 24]>>,
    still_wanted: impl Fn() -> bool + Send + 'static,
    done: impl FnOnce(Result<PreparedTrack, String>) + Send + 'static,
) {
    let eq_params = Arc::clone(eq_params);
    let spectrum_24 = Arc::clone(spectrum_24);
    thread::spawn(move || {
        let attempt = |track: &TrackItem| {
            std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                let mut prepared = prepare_track(track, &eq_params, &spectrum_24)?;
                if start_at > 0.0 {
                    let sought = prepared.source.try_seek(Duration::from_secs_f64(start_at));
                    let broken = prepared
                        .health
                        .as_ref()
                        .is_some_and(|h| h.broken.load(Ordering::Relaxed));
                    if broken {
                        return Err(connection_lost());
                    }
                    if sought.is_ok() {
                        prepared.started_at = start_at;
                    }
                }
                Ok(prepared)
            }))
            .unwrap_or_else(|_| Err(tr("Không giải mã được bài này", "Couldn't decode this song").to_string()))
        };
        let mut result = attempt(&track);
        if result.is_err() && track.source != TrackSource::Local && still_wanted() {
            thread::sleep(Duration::from_millis(400));
            if still_wanted() {
                result = attempt(&track);
            }
            if result.is_err() && still_wanted() {
                for sub in search_substitutes(&track) {
                    if !still_wanted() {
                        break;
                    }
                    if let Ok(mut prepared) = attempt(&sub.track) {
                        prepared.substitute_source = (!sub.same_upload).then_some(sub.track.source);
                        result = Ok(prepared);
                        break;
                    }
                }
            }
        }
        done(result);
    });
}

fn connection_lost() -> String {
    tr(
        "Mất kết nối giữa bài. Bấm phát để nghe tiếp.",
        "The connection dropped mid-song. Press play to continue.",
    )
    .to_string()
}

fn search_substitutes(track: &TrackItem) -> Vec<sources::substitute::Substitute> {
    tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .map(|rt| rt.block_on(sources::substitute::find_substitutes(track)))
        .unwrap_or_default()
}

fn probe_local_duration(path: &str) -> Option<u64> {
    let file = File::open(path).ok()?;
    let mss = MediaSourceStream::new(Box::new(file), Default::default());
    let mut hint = Hint::new();
    if let Some(ext) = std::path::Path::new(path)
        .extension()
        .and_then(|e| e.to_str())
    {
        hint.with_extension(ext);
    }
    let probe = symphonia::default::get_probe()
        .format(
            &hint,
            mss,
            &FormatOptions {
                enable_gapless: true,
                ..Default::default()
            },
            &MetadataOptions::default(),
        )
        .ok()?;
    let track = probe
        .format
        .tracks()
        .iter()
        .find(|t| {
            t.codec_params.codec != CODEC_TYPE_NULL
                && (t.codec_params.sample_rate.is_some() || t.codec_params.channels.is_some())
                && symphonia::default::get_codecs()
                    .make(&t.codec_params, &DecoderOptions::default())
                    .is_ok()
        })
        .or_else(|| probe.format.default_track())?;
    let base = track.codec_params.time_base?;
    let frames = track.codec_params.n_frames?;
    let time = base.calc_time(frames);
    Some(time.seconds + if time.frac >= 0.5 { 1 } else { 0 })
}

static GLOBAL_AUDIO: OnceLock<AudioEngine> = OnceLock::new();

pub fn global_audio() -> &'static AudioEngine {
    GLOBAL_AUDIO.get_or_init(AudioEngine::new)
}

/// Bài hiện tại phát được bấy nhiêu giây thì mở sẵn bài kế tiếp.
const PREFETCH_AFTER_SECS: f64 = 10.0;
/// Còn bấy nhiêu giây trước lúc chuyển bài thì mở sẵn trong mọi trường hợp.
const PREFETCH_LEAD_SECS: f64 = 45.0;
/// Bài kế tiếp dài hơn mức này chỉ mở gần cuối bài, để không giữ nhiều RAM quá lâu.
const PREFETCH_LONG_TRACK_SECS: u64 = 15 * 60;
const PREFETCH_RETRY: Duration = Duration::from_secs(15);
/// Phần còn lại ngắn hơn mức này thì phát nối tiếp, không trộn hai bài.
const MIN_CROSSFADE_SECS: f64 = 0.5;

/// Bài đứt khi còn hơn mức này thì nối lại, ngắn hơn thì coi như đã hết.
const CUT_SHORT_SECS: f64 = 3.0;
/// Đồng hồ chạy trước nhạc thật quá mức này (mạng chậm làm nhạc khựng) thì chỉnh lại.
/// Nhạc giải mã đi trước đồng hồ là bình thường, vì loa có bộ đệm.
const CLOCK_DRIFT_SECS: f64 = 1.0;
/// Chờ bấy nhiêu giây trước mỗi lần nối lại. Hết lượt thì dừng, không nhảy bài.
const RECOVERY_DELAYS: [u64; 5] = [0, 2, 5, 10, 20];
/// Nối lại rồi phát thêm được bấy nhiêu giây thì coi như mạng đã ổn.
const RECOVERED_AFTER_SECS: f64 = 10.0;

/// Nhịp của luồng âm thanh. Lúc trộn hai bài thì chạy dày hơn để âm lượng đổi êm.
const TICK: Duration = Duration::from_millis(80);
const FADE_TICK: Duration = Duration::from_millis(20);

/// Đoạn đầu đủ lớn để điện thoại không bị hụt mạng ngay khi bắt đầu phát.
const STREAM_FIRST_CHUNK_BYTES: u64 = 192 * 1024;
const STREAM_CHUNK_BYTES: u64 = 512 * 1024;
const YT_USER_AGENT: &str = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15";

struct StreamBuf {
    data: Vec<u8>,
    total_len: Option<u64>,
    finished: bool,
    error: Option<String>,
}

struct ProgressiveStreamReader {
    shared: Arc<(Mutex<StreamBuf>, Condvar)>,
    cancelled: Arc<AtomicBool>,
    pos: u64,
    /// Đang bật thì trình đọc MP4 chỉ đọc tới, không quét hết file.
    forward_only: Arc<AtomicBool>,
    health: Arc<StreamHealth>,
}

impl ProgressiveStreamReader {
    fn new(shared: Arc<(Mutex<StreamBuf>, Condvar)>, cancelled: Arc<AtomicBool>) -> Self {
        Self {
            shared,
            cancelled,
            pos: 0,
            forward_only: Arc::default(),
            health: Arc::default(),
        }
    }
}

/// Tải lần lượt từng đoạn vào bộ đệm cho tới khi hết bài hoặc bài bị đổi.
async fn download_parts(
    client: &reqwest::Client,
    parts: &[Part],
    shared: &(Mutex<StreamBuf>, Condvar),
    cancelled: &AtomicBool,
) {
    for part in parts {
        if cancelled.load(Ordering::Relaxed) {
            return;
        }
        let fetched = fetch_part(client, part).await;
        let failed = fetched.is_err();
        if let Ok(mut buf) = shared.0.lock() {
            match fetched {
                Ok(bytes) => buf.data.extend_from_slice(&bytes),
                Err(err) => buf.error = Some(err),
            }
        }
        shared.1.notify_all();
        if failed {
            return;
        }
    }
    if let Ok(mut buf) = shared.0.lock() {
        buf.total_len = Some(buf.data.len() as u64);
        buf.finished = true;
    }
    shared.1.notify_all();
}

/// MP4 có mục lục nằm trước phần tiếng thì đọc lần lượt từ đầu là phát được.
/// Trả về `None` khi phần đã tải còn quá ngắn để biết.
fn mp4_index_comes_first(head: &[u8]) -> Option<bool> {
    let mut at = 0usize;
    loop {
        let header = head.get(at..at + 8)?;
        let size = u32::from_be_bytes([header[0], header[1], header[2], header[3]]) as usize;
        match &header[4..8] {
            b"moov" => return Some(true),
            b"moof" | b"mdat" => return Some(false),
            kind if size < 8 || (at == 0 && kind != b"ftyp") => return Some(false),
            _ => at += size,
        }
    }
}

impl ProgressiveStreamReader {
    /// Chờ đủ phần đầu để biết mục lục MP4 có nằm trước phần tiếng không.
    fn wait_for_index_order(&self) -> bool {
        let (lock, cvar) = &*self.shared;
        let Ok(buf) = lock.lock() else { return false };
        let undecided = |buf: &mut StreamBuf| {
            mp4_index_comes_first(&buf.data).is_none()
                && !buf.finished
                && buf.error.is_none()
                && !self.cancelled.load(Ordering::Relaxed)
        };
        cvar.wait_timeout_while(buf, Duration::from_secs(20), undecided)
            .is_ok_and(|(buf, _)| mp4_index_comes_first(&buf.data) == Some(true))
    }
}

impl Drop for ProgressiveStreamReader {
    fn drop(&mut self) {
        self.cancelled.store(true, Ordering::Relaxed);
        self.shared.1.notify_all();
    }
}

impl Read for ProgressiveStreamReader {
    fn read(&mut self, out: &mut [u8]) -> io::Result<usize> {
        if out.is_empty() {
            return Ok(0);
        }
        let (lock, cvar) = &*self.shared;
        let mut buf = lock
            .lock()
            .map_err(|_| io::Error::other("Stream mutex poisoned"))?;
        loop {
            let avail = buf.data.len() as u64;
            if self.pos < avail {
                let start = self.pos as usize;
                let n = out.len().min(buf.data.len() - start);
                out[..n].copy_from_slice(&buf.data[start..start + n]);
                self.pos += n as u64;
                return Ok(n);
            }
            if let Some(ref err) = buf.error {
                self.health.broken.store(true, Ordering::Relaxed);
                return Err(io::Error::other(err.clone()));
            }
            if buf.finished {
                if buf.total_len.is_some_and(|total| avail < total) {
                    self.health.broken.store(true, Ordering::Relaxed);
                }
                return Ok(0);
            }
            if self.cancelled.load(Ordering::Relaxed) {
                return Err(io::Error::new(
                    io::ErrorKind::Interrupted,
                    "Stream cancelled",
                ));
            }
            let (next_buf, wait_res) = cvar
                .wait_timeout(buf, Duration::from_secs(20))
                .map_err(|_| io::Error::other("Stream mutex poisoned"))?;
            buf = next_buf;
            if wait_res.timed_out()
                && self.pos >= buf.data.len() as u64
                && !buf.finished
                && buf.error.is_none()
            {
                self.health.broken.store(true, Ordering::Relaxed);
                return Err(io::Error::new(
                    io::ErrorKind::TimedOut,
                    "Stream chunk timeout",
                ));
            }
        }
    }
}

impl Seek for ProgressiveStreamReader {
    fn seek(&mut self, from: SeekFrom) -> io::Result<u64> {
        let (lock, cvar) = &*self.shared;
        let next_pos: i64 = match from {
            SeekFrom::Start(n) => n as i64,
            SeekFrom::Current(delta) => (self.pos as i64).saturating_add(delta),
            SeekFrom::End(delta) => {
                let mut buf = lock
                    .lock()
                    .map_err(|_| io::Error::other("Stream mutex poisoned"))?;
                loop {
                    if let Some(total) = buf.total_len {
                        break (total as i64).saturating_add(delta);
                    }
                    if buf.finished {
                        break (buf.data.len() as i64).saturating_add(delta);
                    }
                    if let Some(ref err) = buf.error {
                        return Err(io::Error::other(err.clone()));
                    }
                    let (next_buf, wait_res) = cvar
                        .wait_timeout(buf, Duration::from_secs(20))
                        .map_err(|_| io::Error::other("Stream mutex poisoned"))?;
                    buf = next_buf;
                    if wait_res.timed_out() && buf.total_len.is_none() && !buf.finished {
                        return Err(io::Error::new(
                            io::ErrorKind::TimedOut,
                            "Stream length timeout",
                        ));
                    }
                }
            }
        };
        if next_pos < 0 {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "Invalid seek before start",
            ));
        }
        self.pos = next_pos as u64;
        Ok(self.pos)
    }
}

impl MediaSource for ProgressiveStreamReader {
    fn is_seekable(&self) -> bool {
        !self.forward_only.load(Ordering::Relaxed)
    }

    fn byte_len(&self) -> Option<u64> {
        self.shared.0.lock().ok().and_then(|b| b.total_len)
    }
}

struct SymphoniaStreamSource {
    format: Box<dyn FormatReader>,
    decoder: Box<dyn SymphoniaDecoder>,
    track_id: u32,
    spec: SignalSpec,
    sample_buf: SampleBuffer<f32>,
    buf_frames: usize,
    sample_idx: usize,
    total_duration: Option<Duration>,
    time_base: Option<TimeBase>,
    health: Arc<StreamHealth>,
}

impl SymphoniaStreamSource {
    fn new(reader: ProgressiveStreamReader, ext_hint: Option<&str>) -> Result<Self, String> {
        // Mặc định symphonia quét mọi phần của MP4 trước khi phát, nghĩa là chờ tải xong cả
        // file. Chỉ cho đọc tới lúc mở, sau đó bật lại để tua được.
        let index_first = reader.wait_for_index_order();
        let forward_only = Arc::clone(&reader.forward_only);
        forward_only.store(index_first, Ordering::Relaxed);
        let health = Arc::clone(&reader.health);
        let opened = Self::new_from_media_source(Box::new(reader), ext_hint);
        forward_only.store(false, Ordering::Relaxed);
        opened.map(|source| Self { health, ..source })
    }

    fn new_from_media_source(
        source: Box<dyn MediaSource>,
        ext_hint: Option<&str>,
    ) -> Result<Self, String> {
        let mut hint = Hint::new();
        if let Some(ext) = ext_hint {
            hint.with_extension(ext);
        }
        let mss = MediaSourceStream::new(source, Default::default());
        let format_opts = FormatOptions {
            enable_gapless: true,
            ..Default::default()
        };
        let probed = symphonia::default::get_probe()
            .format(&hint, mss, &format_opts, &MetadataOptions::default())
            .map_err(|e| format!("probe: {e}"))?;

        let (track_id, codec_params, total_duration) = {
            let track = probed
                .format
                .tracks()
                .iter()
                .find(|t| {
                    t.codec_params.codec != CODEC_TYPE_NULL
                        && (t.codec_params.sample_rate.is_some()
                            || t.codec_params.channels.is_some())
                        && symphonia::default::get_codecs()
                            .make(&t.codec_params, &DecoderOptions::default())
                            .is_ok()
                })
                .or_else(|| {
                    probed
                        .format
                        .default_track()
                        .filter(|t| t.codec_params.codec != CODEC_TYPE_NULL)
                })
                .or_else(|| {
                    probed
                        .format
                        .tracks()
                        .iter()
                        .find(|t| t.codec_params.codec != CODEC_TYPE_NULL)
                })
                .ok_or_else(|| tr("Không tìm thấy track âm thanh hợp lệ", "No playable audio found").to_string())?;
            let total_dur = track
                .codec_params
                .time_base
                .zip(track.codec_params.n_frames)
                .map(|(base, frames)| {
                    let t = base.calc_time(frames);
                    Duration::from_secs(t.seconds)
                        + Duration::from_nanos((t.frac * 1_000_000_000.0) as u64)
                });
            (track.id, track.codec_params.clone(), total_dur)
        };

        let mut decoder = symphonia::default::get_codecs()
            .make(&codec_params, &DecoderOptions::default())
            .map_err(|e| format!("codec: {e}"))?;
        let mut format = probed.format;

        let mut decode_errors = 0usize;
        let (spec, sample_buf, buf_frames) = loop {
            let packet = format.next_packet().map_err(|e| format!("packet: {e}"))?;
            if packet.track_id() != track_id {
                continue;
            }
            match decoder.decode(&packet) {
                Ok(decoded) => {
                    if decoded.frames() == 0 {
                        continue;
                    }
                    let spec = *decoded.spec();
                    let frames = decoded.capacity();
                    let mut buf = SampleBuffer::<f32>::new(frames as u64, spec);
                    buf.copy_interleaved_ref(decoded);
                    break (spec, buf, frames);
                }
                Err(SymphoniaError::DecodeError(e)) => {
                    decode_errors += 1;
                    if decode_errors > 3 {
                        return Err(format!("decode: {e}"));
                    }
                }
                Err(e) => return Err(format!("decode: {e}")),
            }
        };

        if sample_buf.samples().is_empty() {
            return Err(tr("Luồng không có dữ liệu mẫu âm thanh", "The stream has no audio data").to_string());
        }

        Ok(Self {
            format,
            decoder,
            track_id,
            spec,
            sample_buf,
            buf_frames,
            sample_idx: 0,
            total_duration,
            time_base: codec_params.time_base,
            health: Arc::default(),
        })
    }
}

impl Iterator for SymphoniaStreamSource {
    type Item = f32;

    #[inline]
    fn next(&mut self) -> Option<f32> {
        loop {
            let samples = self.sample_buf.samples();
            if self.sample_idx < samples.len() {
                let s = samples[self.sample_idx];
                self.sample_idx += 1;
                return Some(s);
            }

            let mut decode_errors = 0usize;
            loop {
                let packet = match self.format.next_packet() {
                    Ok(p) => p,
                    Err(_) => return None,
                };
                if packet.track_id() != self.track_id {
                    continue;
                }
                match self.decoder.decode(&packet) {
                    Ok(decoded) => {
                        if decoded.frames() == 0 {
                            continue;
                        }
                        if decoded.capacity() > self.buf_frames || *decoded.spec() != self.spec {
                            self.spec = *decoded.spec();
                            self.buf_frames = decoded.capacity();
                            self.sample_buf =
                                SampleBuffer::<f32>::new(self.buf_frames as u64, self.spec);
                        }
                        self.sample_buf.copy_interleaved_ref(decoded);
                        self.sample_idx = 0;
                        if let Some(base) = self.time_base {
                            let time = base.calc_time(packet.ts());
                            self.health.set_position(time.seconds as f64 + time.frac);
                        }
                        break;
                    }
                    Err(SymphoniaError::DecodeError(_)) => {
                        decode_errors += 1;
                        if decode_errors > 50 {
                            return None;
                        }
                    }
                    Err(_) => return None,
                }
            }
        }
    }
}

impl Source for SymphoniaStreamSource {
    #[inline]
    fn current_frame_len(&self) -> Option<usize> {
        Some(self.sample_buf.samples().len().saturating_sub(self.sample_idx))
    }

    #[inline]
    fn channels(&self) -> u16 {
        self.spec.channels.count() as u16
    }

    #[inline]
    fn sample_rate(&self) -> u32 {
        self.spec.rate
    }

    #[inline]
    fn total_duration(&self) -> Option<Duration> {
        self.total_duration
    }

    fn try_seek(&mut self, pos: Duration) -> Result<(), SeekError> {
        let sought = self.format.seek(
            SeekMode::Coarse,
            SeekTo::Time {
                time: pos.as_secs_f64().into(),
                track_id: Some(self.track_id),
            },
        );
        // Đứt mạng lúc đang tua thì nối lại ở chỗ người nghe muốn tới.
        if sought.is_ok() || self.health.broken.load(Ordering::Relaxed) {
            self.health.set_position(pos.as_secs_f64());
        }
        sought.map_err(|_| SeekError::NotSupported {
            underlying_source: "SymphoniaStreamSource",
        })?;
        self.decoder.reset();
        self.sample_idx = self.sample_buf.samples().len();
        Ok(())
    }
}

/// Giải mã âm thanh trên một luồng riêng và đẩy sẵn ~2 giây PCM vào bộ đệm.
/// Nhờ vậy callback âm thanh thời gian thực của iOS/Android không bao giờ bị
/// chặn bởi giải mã gói tin, khóa mutex hay chờ mạng -> hết rè và khựng.
const PCM_CHUNK_SAMPLES: usize = 2048;
const PCM_BUFFER_CHUNKS: usize = 96;
const PCM_REBUFFER_MIN_CHUNKS: usize = 4;
const PCM_FADE_SAMPLES: usize = 64;

struct PendingSeek {
    epoch: u64,
    pos: Duration,
    reply: Sender<Result<(), SeekError>>,
}

struct BufferedPcmSource {
    rx: Receiver<(u64, Vec<f32>)>,
    seek_slot: Arc<Mutex<Option<PendingSeek>>>,
    seek_epoch: Arc<AtomicU64>,
    stopped: Arc<AtomicBool>,
    channels: u16,
    sample_rate: u32,
    total_duration: Option<Duration>,
    current: Vec<f32>,
    idx: usize,
    epoch: u64,
    /// Khi mạng khựng làm cạn 2 giây đệm, chờ gom lại vài gói rồi mới phát tiếp
    /// thay vì giật cục từng mẫu.
    rebuf_queue: Vec<Vec<f32>>,
    rebuf_idx: usize,
    underrun: bool,
    fade_in_remaining: usize,
    last_sample: f32,
    finished: bool,
}

impl BufferedPcmSource {
    fn new<S>(mut inner: S) -> Self
    where
        S: Source<Item = f32> + Send + 'static,
    {
        let channels = inner.channels().max(1);
        let sample_rate = inner.sample_rate().max(8000);
        let total_duration = inner.total_duration();
        let (tx, rx) = sync_channel::<(u64, Vec<f32>)>(PCM_BUFFER_CHUNKS);
        let seek_slot: Arc<Mutex<Option<PendingSeek>>> = Arc::new(Mutex::new(None));
        let seek_epoch = Arc::new(AtomicU64::new(0));
        let stopped = Arc::new(AtomicBool::new(false));

        let bg_seek = Arc::clone(&seek_slot);
        let bg_epoch = Arc::clone(&seek_epoch);
        let bg_stop = Arc::clone(&stopped);

        thread::spawn(move || {
            let mut local_epoch = 0u64;
            loop {
                if bg_stop.load(Ordering::Relaxed) {
                    return;
                }
                if bg_epoch.load(Ordering::Acquire) != local_epoch {
                    if let Ok(mut slot) = bg_seek.lock() {
                        if let Some(req) = slot.take() {
                            local_epoch = req.epoch;
                            let res = inner.try_seek(req.pos);
                            let _ = req.reply.send(res);
                        }
                    }
                }

                let mut chunk = Vec::with_capacity(PCM_CHUNK_SAMPLES);
                let mut hit_eof = false;
                for _ in 0..PCM_CHUNK_SAMPLES {
                    if bg_stop.load(Ordering::Relaxed)
                        || bg_epoch.load(Ordering::Acquire) != local_epoch
                    {
                        break;
                    }
                    match inner.next() {
                        Some(s) => chunk.push(s),
                        None => {
                            hit_eof = true;
                            break;
                        }
                    }
                }

                if bg_stop.load(Ordering::Relaxed) {
                    return;
                }
                if bg_epoch.load(Ordering::Acquire) != local_epoch {
                    // Đã có lệnh tua mới, bỏ gói cũ đi để tua ngay.
                    continue;
                }
                if !chunk.is_empty() && tx.send((local_epoch, chunk)).is_err() {
                    return;
                }
                if hit_eof {
                    return;
                }
            }
        });

        // Chờ nhẹ tối đa ~120ms để có sẵn vài gói PCM đầu trước khi đưa vào loa.
        let mut current = Vec::new();
        let mut rebuf_queue = Vec::new();
        let deadline = Instant::now() + Duration::from_millis(120);
        for _ in 0..PCM_REBUFFER_MIN_CHUNKS {
            let rem = deadline.saturating_duration_since(Instant::now());
            if rem.is_zero() {
                break;
            }
            match rx.recv_timeout(rem) {
                Ok((0, chunk)) => {
                    if current.is_empty() {
                        current = chunk;
                    } else {
                        rebuf_queue.push(chunk);
                    }
                }
                Ok(_) => {}
                Err(_) => break,
            }
        }

        Self {
            rx,
            seek_slot,
            seek_epoch,
            stopped,
            channels,
            sample_rate,
            total_duration,
            current,
            idx: 0,
            epoch: 0,
            rebuf_queue,
            rebuf_idx: 0,
            underrun: false,
            fade_in_remaining: 0,
            last_sample: 0.0,
            finished: false,
        }
    }

    fn pull_next_chunk(&mut self) -> bool {
        if self.rebuf_idx < self.rebuf_queue.len() {
            self.current = std::mem::take(&mut self.rebuf_queue[self.rebuf_idx]);
            self.rebuf_idx += 1;
            if self.rebuf_idx >= self.rebuf_queue.len() {
                self.rebuf_queue.clear();
                self.rebuf_idx = 0;
            }
            self.idx = 0;
            return !self.current.is_empty();
        }
        loop {
            match self.rx.try_recv() {
                Ok((ep, chunk)) => {
                    if ep != self.epoch {
                        continue;
                    }
                    if !chunk.is_empty() {
                        self.current = chunk;
                        self.idx = 0;
                        return true;
                    }
                }
                Err(TryRecvError::Empty) => return false,
                Err(TryRecvError::Disconnected) => {
                    self.finished = true;
                    return false;
                }
            }
        }
    }
}

impl Drop for BufferedPcmSource {
    fn drop(&mut self) {
        self.stopped.store(true, Ordering::Relaxed);
    }
}

impl Iterator for BufferedPcmSource {
    type Item = f32;

    #[inline]
    fn next(&mut self) -> Option<f32> {
        if self.finished && self.idx >= self.current.len() && self.rebuf_idx >= self.rebuf_queue.len()
        {
            return None;
        }

        if self.underrun {
            // Đang chờ gom lại ít nhất vài gói PCM để tránh rè/giật cục.
            loop {
                match self.rx.try_recv() {
                    Ok((ep, chunk)) => {
                        if ep == self.epoch && !chunk.is_empty() {
                            self.rebuf_queue.push(chunk);
                            if self.rebuf_queue.len() >= PCM_REBUFFER_MIN_CHUNKS {
                                self.underrun = false;
                                self.fade_in_remaining = PCM_FADE_SAMPLES;
                                break;
                            }
                        }
                    }
                    Err(TryRecvError::Empty) => {
                        // Hạ dần về 0 mượt để không phát tiếng tách khi hụt đệm.
                        self.last_sample *= 0.92;
                        if self.last_sample.abs() < 1e-5 {
                            self.last_sample = 0.0;
                        }
                        return Some(self.last_sample);
                    }
                    Err(TryRecvError::Disconnected) => {
                        self.finished = true;
                        self.underrun = false;
                        if self.rebuf_queue.is_empty() {
                            return None;
                        }
                        self.fade_in_remaining = PCM_FADE_SAMPLES;
                        break;
                    }
                }
            }
        }

        if self.idx >= self.current.len() && !self.pull_next_chunk() {
            if self.finished {
                return None;
            }
            self.underrun = true;
            self.last_sample *= 0.92;
            return Some(self.last_sample);
        }

        let mut s = self.current[self.idx];
        self.idx += 1;
        if self.fade_in_remaining > 0 {
            let done = PCM_FADE_SAMPLES - self.fade_in_remaining + 1;
            s *= (done as f32) / (PCM_FADE_SAMPLES as f32);
            self.fade_in_remaining -= 1;
        }
        self.last_sample = s;
        Some(s)
    }
}

impl Source for BufferedPcmSource {
    #[inline]
    fn current_frame_len(&self) -> Option<usize> {
        None
    }

    #[inline]
    fn channels(&self) -> u16 {
        self.channels
    }

    #[inline]
    fn sample_rate(&self) -> u32 {
        self.sample_rate
    }

    #[inline]
    fn total_duration(&self) -> Option<Duration> {
        self.total_duration
    }

    fn try_seek(&mut self, pos: Duration) -> Result<(), SeekError> {
        if self.finished {
            return Err(SeekError::NotSupported {
                underlying_source: "BufferedPcmSource",
            });
        }
        let next_epoch = self.epoch + 1;
        let (reply_tx, reply_rx) = channel();
        if let Ok(mut slot) = self.seek_slot.lock() {
            *slot = Some(PendingSeek {
                epoch: next_epoch,
                pos,
                reply: reply_tx,
            });
        }
        self.seek_epoch.store(next_epoch, Ordering::Release);
        self.epoch = next_epoch;
        self.current.clear();
        self.idx = 0;
        self.rebuf_queue.clear();
        self.rebuf_idx = 0;
        self.underrun = false;
        self.fade_in_remaining = PCM_FADE_SAMPLES;

        // Xả bộ đệm cũ để giải phóng luồng giải mã nếu nó đang chờ tx.send().
        while self.rx.try_recv().is_ok() {}

        let deadline = Instant::now() + Duration::from_secs(5);
        loop {
            match reply_rx.try_recv() {
                Ok(res) => return res,
                Err(TryRecvError::Disconnected) => {
                    return Err(SeekError::NotSupported {
                        underlying_source: "BufferedPcmSource",
                    });
                }
                Err(TryRecvError::Empty) => {
                    // Tiếp tục xả gói thuộc epoch cũ nếu luồng giải mã vừa đẩy thêm.
                    while let Ok((ep, chunk)) = self.rx.try_recv() {
                        if ep == next_epoch && !chunk.is_empty() {
                            self.rebuf_queue.push(chunk);
                        }
                    }
                    if Instant::now() >= deadline {
                        return Err(SeekError::NotSupported {
                            underlying_source: "BufferedPcmSource",
                        });
                    }
                    thread::sleep(Duration::from_millis(2));
                }
            }
        }
    }
}

fn extract_query_u64(url: &str, key: &str) -> Option<u64> {
    let (_, query) = url.split_once('?')?;
    for pair in query.split('&') {
        if let Some((k, v)) = pair.split_once('=') {
            if k == key {
                if let Ok(parsed) = v.parse::<u64>() {
                    return Some(parsed);
                }
            }
        }
    }
    None
}

async fn fetch_yt_range_chunk(
    client: &reqwest::Client,
    base_url: &str,
    start: u64,
    end: u64,
) -> Result<Vec<u8>, String> {
    let sep = if base_url.contains('?') { '&' } else { '?' };
    let ranged_url = format!("{base_url}{sep}range={start}-{end}");
    let mut last_err = String::new();
    for attempt in 0..2 {
        let res = client
            .get(&ranged_url)
            .header("Accept", "*/*")
            .header("User-Agent", YT_USER_AGENT)
            .header("Referer", "https://music.youtube.com/")
            .send()
            .await;
        match res {
            Ok(resp) if resp.status().is_success() => match resp.bytes().await {
                Ok(b) => return Ok(b.to_vec()),
                Err(e) => last_err = e.to_string(),
            },
            Ok(resp) => last_err = format!("HTTP stream status: {}", resp.status()),
            Err(e) => last_err = e.to_string(),
        }
        if attempt == 0 {
            tokio::time::sleep(Duration::from_millis(120)).await;
        }
    }
    Err(last_err)
}

impl AudioEngine {
    pub fn new() -> Self {
        let (tx, rx) = channel::<AudioCommand>();
        let thread_tx = tx.clone();
        let status = Arc::new(Mutex::new(PlaybackSnapshot::default()));
        let eq_params = Arc::new(Mutex::new(EqDspParams::default()));
        let spectrum_24 = Arc::new(Mutex::new([0.0f32; 24]));
        let queue_state = Arc::new(Mutex::new(QueueState {
            tracks: Vec::new(),
            index: 0,
            repeat_mode: "all".to_string(),
            shuffle: false,
            upcoming: None,
            current_removed: false,
            removed_was_last: false,
        }));
        let tracker = Arc::new(PlaybackTracker::default());

        Self::spawn_audio_thread(
            rx,
            thread_tx,
            Arc::clone(&queue_state),
            Arc::clone(&status),
            Arc::clone(&eq_params),
            Arc::clone(&spectrum_24),
            Arc::clone(&tracker),
        );

        Self {
            sender: Mutex::new(tx),
            status,
            eq_params,
            spectrum_24,
            queue_state,
            tracker,
        }
    }

    fn open_online_audio_stream(track: &TrackItem) -> Result<(ProgressiveStreamReader, u64), String> {
        let rt = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .map_err(|e| e.to_string())?;

        let (audio, resolved_dur) = rt.block_on(async {
            match track.source {
                TrackSource::YouTube => {
                    let resolved = sources::youtube::resolve_youtube_music_stream(
                        &track.path_or_url,
                        &track.title,
                        &track.artist,
                    )
                    .await?;
                    let url = resolved.stream_url.ok_or_else(|| {
                        tr("Không lấy được luồng audio trực tiếp từ YouTube", "Couldn't get an audio stream from YouTube").to_string()
                    })?;
                    let dur = if resolved.duration_secs > 0 {
                        resolved.duration_secs
                    } else {
                        track.duration_secs
                    };
                    Ok((OnlineAudio::File(url), dur))
                }
                TrackSource::Audius => {
                    let url = if !track.path_or_url.starts_with("http") {
                        format!(
                            "https://api.audius.co/v1/tracks/{}/stream?app_name=Spytify",
                            track.path_or_url
                        )
                    } else {
                        track.path_or_url.clone()
                    };
                    Ok((OnlineAudio::File(url), track.duration_secs))
                }
                TrackSource::SoundCloud => {
                    let audio =
                        sources::soundcloud::resolve_soundcloud_stream(&track.path_or_url).await?;
                    Ok((audio, track.duration_secs))
                }
                TrackSource::Catalog => {
                    let url = crate::catalog::resolve_catalog_stream_url(
                        &track.id,
                        &track.path_or_url,
                    )
                    .await?;
                    Ok((OnlineAudio::File(url), track.duration_secs))
                }
                TrackSource::Local => Err("Local track uses file reader".to_string()),
            }
        })?;

        let client = reqwest::Client::builder()
            .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36")
            .redirect(reqwest::redirect::Policy::limited(10))
            .connect_timeout(Duration::from_secs(10))
            // Giới hạn thời gian chờ dữ liệu, không giới hạn cả lượt tải: bài dài cần hơn 30 giây.
            .read_timeout(Duration::from_secs(20))
            .build()
            .map_err(|e| e.to_string())?;

        let cancelled = Arc::new(AtomicBool::new(false));
        let youtube_url = match &audio {
            OnlineAudio::File(url)
                if track.source == TrackSource::YouTube || url.contains("googlevideo.com") =>
            {
                Some(url.clone())
            }
            _ => None,
        };

        if let Some(stream_url) = youtube_url {
            let (first_chunk, total_len) = rt.block_on(async {
                let mut total = extract_query_u64(&stream_url, "clen");
                if total.is_none() {
                    if let Ok(head_res) = client
                        .head(&stream_url)
                        .header("User-Agent", YT_USER_AGENT)
                        .header("Referer", "https://music.youtube.com/")
                        .send()
                        .await
                    {
                        total = head_res.content_length();
                    }
                }
                let first_end = total
                    .map(|t| (STREAM_FIRST_CHUNK_BYTES - 1).min(t.saturating_sub(1)))
                    .unwrap_or(STREAM_FIRST_CHUNK_BYTES - 1);
                let chunk = fetch_yt_range_chunk(&client, &stream_url, 0, first_end)
                    .await
                    // Link hết hạn thì lần mở sau phải xin link mới.
                    .inspect_err(|_| sources::youtube::forget_youtube_stream(&track.path_or_url))?;
                Ok::<(Vec<u8>, Option<u64>), String>((chunk, total))
            })?;

            if first_chunk.len() < 1024 {
                return Err(tr("Luồng âm thanh phản hồi quá ngắn", "The audio stream is too short").to_string());
            }

            let initial_len = first_chunk.len() as u64;
            let already_done = total_len.map(|t| initial_len >= t).unwrap_or(false)
                || initial_len < STREAM_FIRST_CHUNK_BYTES;

            let shared = Arc::new((
                Mutex::new(StreamBuf {
                    data: first_chunk,
                    total_len,
                    finished: already_done,
                    error: None,
                }),
                Condvar::new(),
            ));

            if !already_done {
                let bg_shared = Arc::clone(&shared);
                let bg_cancel = Arc::clone(&cancelled);
                let bg_track_url = track.path_or_url.clone();
                thread::spawn(move || {
                    let Ok(bg_rt) = tokio::runtime::Builder::new_current_thread()
                        .enable_all()
                        .build()
                    else {
                        if let Ok(mut b) = bg_shared.0.lock() {
                            b.error = Some(tr("Không khởi tạo được tokio runtime", "Couldn't start the audio runtime").to_string());
                            bg_shared.1.notify_all();
                        }
                        return;
                    };

                    bg_rt.block_on(async move {
                        let mut offset = initial_len;
                        let mut failures = 0u32;
                        while !bg_cancel.load(Ordering::Relaxed) {
                            if let Some(t) = total_len {
                                if offset >= t {
                                    break;
                                }
                            }
                            let end = total_len
                                .map(|t| (offset + STREAM_CHUNK_BYTES - 1).min(t.saturating_sub(1)))
                                .unwrap_or(offset + STREAM_CHUNK_BYTES - 1);

                            match fetch_yt_range_chunk(&client, &stream_url, offset, end).await {
                                Ok(chunk) => {
                                    let got = chunk.len() as u64;
                                    if got == 0 {
                                        break;
                                    }
                                    failures = 0;
                                    offset += got;
                                    if let Ok(mut b) = bg_shared.0.lock() {
                                        b.data.extend_from_slice(&chunk);
                                        bg_shared.1.notify_all();
                                    }
                                    if got < STREAM_CHUNK_BYTES && total_len.is_none() {
                                        break;
                                    }
                                }
                                // 403/410 là link YouTube hết hạn hoặc đổi IP 4G/Wi-Fi:
                                // bỏ cache link ngay để Recovery lấy link mới tức thì.
                                Err(err) if err.contains("403") || err.contains("410") => {
                                    sources::youtube::forget_youtube_stream(&bg_track_url);
                                    if let Ok(mut b) = bg_shared.0.lock() {
                                        b.error = Some(err);
                                        bg_shared.1.notify_all();
                                    }
                                    return;
                                }
                                // Mạng chập chờn: nhạc còn trong bộ đệm nên cứ thử lại nhanh.
                                Err(_) if failures < 4 => {
                                    let wait_ms = match failures {
                                        0 => 400,
                                        1 => 1000,
                                        2 => 2000,
                                        _ => 3000,
                                    };
                                    tokio::time::sleep(Duration::from_millis(wait_ms)).await;
                                    failures += 1;
                                }
                                Err(err) => {
                                    sources::youtube::forget_youtube_stream(&bg_track_url);
                                    if let Ok(mut b) = bg_shared.0.lock() {
                                        b.error = Some(err);
                                        bg_shared.1.notify_all();
                                    }
                                    return;
                                }
                            }
                        }

                        if let Ok(mut b) = bg_shared.0.lock() {
                            if b.total_len.is_none() {
                                b.total_len = Some(b.data.len() as u64);
                            }
                            b.finished = true;
                            bg_shared.1.notify_all();
                        }
                    });
                });
            }

            Ok((
                ProgressiveStreamReader::new(shared, cancelled),
                resolved_dur,
            ))
        } else {
            let shared = Arc::new((
                Mutex::new(StreamBuf {
                    data: Vec::new(),
                    total_len: None,
                    finished: false,
                    error: None,
                }),
                Condvar::new(),
            ));

            let bg_shared = Arc::clone(&shared);
            let bg_cancel = Arc::clone(&cancelled);
            thread::spawn(move || {
                let Ok(bg_rt) = tokio::runtime::Builder::new_current_thread()
                    .enable_all()
                    .build()
                else {
                    if let Ok(mut b) = bg_shared.0.lock() {
                        b.error = Some(tr("Không khởi tạo được tokio runtime", "Couldn't start the audio runtime").to_string());
                        bg_shared.1.notify_all();
                    }
                    return;
                };

                bg_rt.block_on(async move {
                    let stream_url = match audio {
                        OnlineAudio::File(url) => url,
                        OnlineAudio::Parts(parts) => {
                            download_parts(&client, &parts, &bg_shared, &bg_cancel).await;
                            return;
                        }
                    };
                    let res = client
                        .get(&stream_url)
                        .header("Accept", "*/*")
                        .send()
                        .await;
                    let mut resp = match res {
                        Ok(r) if r.status().is_success() => r,
                        Ok(r) => {
                            if let Ok(mut b) = bg_shared.0.lock() {
                                b.error = Some(format!("HTTP stream status: {}", r.status()));
                                bg_shared.1.notify_all();
                            }
                            return;
                        }
                        Err(e) => {
                            if let Ok(mut b) = bg_shared.0.lock() {
                                b.error = Some(e.to_string());
                                bg_shared.1.notify_all();
                            }
                            return;
                        }
                    };

                    if let Some(len) = resp.content_length() {
                        if let Ok(mut b) = bg_shared.0.lock() {
                            b.total_len = Some(len);
                            bg_shared.1.notify_all();
                        }
                    }

                    while !bg_cancel.load(Ordering::Relaxed) {
                        match resp.chunk().await {
                            Ok(Some(chunk)) => {
                                if !chunk.is_empty() {
                                    if let Ok(mut b) = bg_shared.0.lock() {
                                        b.data.extend_from_slice(&chunk);
                                        bg_shared.1.notify_all();
                                    }
                                }
                            }
                            Ok(None) => break,
                            Err(e) => {
                                if let Ok(mut b) = bg_shared.0.lock() {
                                    b.error = Some(e.to_string());
                                    bg_shared.1.notify_all();
                                }
                                return;
                            }
                        }
                    }

                    if let Ok(mut b) = bg_shared.0.lock() {
                        if b.total_len.is_none() {
                            b.total_len = Some(b.data.len() as u64);
                        }
                        b.finished = true;
                        bg_shared.1.notify_all();
                    }
                });
            });

            {
                let (lock, cvar) = &*shared;
                let mut buf = lock
                    .lock()
                    .map_err(|_| "Stream mutex poisoned".to_string())?;
                let start_wait = Instant::now();
                while buf.data.len() < 65_536 && !buf.finished && buf.error.is_none() {
                    let rem = Duration::from_secs(15).saturating_sub(start_wait.elapsed());
                    if rem.is_zero() {
                        return Err(tr("Timeout khi chờ dữ liệu stream", "The stream took too long to respond").to_string());
                    }
                    let (next_buf, _) = cvar
                        .wait_timeout(buf, rem)
                        .map_err(|_| "Stream mutex poisoned".to_string())?;
                    buf = next_buf;
                }
                // Đứt sau khi đã có đủ phần đầu thì cứ phát, lúc hụt sẽ nối lại sau.
                if let Some(err) = buf.error.as_ref().filter(|_| buf.data.len() < 65_536) {
                    return Err(err.clone());
                }
                if buf.data.len() < 1024 {
                    return Err(tr("Luồng âm thanh phản hồi quá ngắn", "The audio stream is too short").to_string());
                }
            }

            Ok((
                ProgressiveStreamReader::new(shared, cancelled),
                resolved_dur,
            ))
        }
    }

    fn spawn_audio_thread(
        rx: Receiver<AudioCommand>,
        thread_sender: Sender<AudioCommand>,
        queue_state: Arc<Mutex<QueueState>>,
        thread_status: Arc<Mutex<PlaybackSnapshot>>,
        eq_params: Arc<Mutex<EqDspParams>>,
        spectrum_24: Arc<Mutex<[f32; 24]>>,
        tracker: Arc<PlaybackTracker>,
    ) {
        thread::spawn(move || {
            let mut _stream: Option<OutputStream> = None;
            let mut stream_handle: Option<OutputStreamHandle> = None;
            let mut sink: Option<Sink> = None;
            let mut volume: f32 = 0.8;
            let speed = std::cell::Cell::new(1.0f32);
            // Số giây của bài đã trôi qua kể từ `since`.
            let played = |since: Instant| since.elapsed().as_secs_f64() * f64::from(speed.get());
            // rodio tính vị trí tua theo thời gian nghe, không theo thời gian của bài.
            let seek_sink = |sink: &Sink, song_secs: f64| {
                sink.try_seek(Duration::from_secs_f64(song_secs / f64::from(speed.get())))
            };
            let mut active_track: Option<TrackItem> = None;
            let mut duration_sec: u64 = 0;
            let mut is_paused = false;
            let mut start_time: Option<Instant> = None;
            let mut elapsed_before_pause: f64 = 0.0;
            let mut last_error: Option<String> = None;
            let mut crossfade_secs: u32 = 0;
            let mut fade: Option<FadeState> = None;
            let mut fade_paused_at: Option<Instant> = None;
            let load_generation = Arc::new(AtomicU64::new(0));
            let mut loading = false;
            let mut play_when_ready = true;
            let mut prefetch: Option<Prefetch> = None;
            let mut prefetch_seq: u64 = 0;
            let mut adopted: Option<Adopted> = None;
            let mut shuffle_seed = random_seed();
            // iOS only: set while the system holds the audio unit (calls, Siri...).
            let mut output_stale = false;
            let mut resume_after_interruption = false;
            // Theo dõi đầu ra phần cứng (AAudio/CoreAudio) bị đứng tiếng âm thầm
            // trên mobile để tự mở lại output thay vì bắt người dùng spam nút Play.
            let mut last_heard_pos: f64 = -1.0;
            let mut last_heard_at: Option<Instant> = None;
            let mut stall_recoveries: u8 = 0;
            let mut restore_playing: Option<bool> = None;
            let mut health: Option<Arc<StreamHealth>> = None;
            let mut recovery: Option<Recovery> = None;

            let init_output = |sink_opt: &mut Option<Sink>,
                               stream_opt: &mut Option<OutputStream>,
                               handle_opt: &mut Option<OutputStreamHandle>,
                               vol: f32| {
                if let Ok((s, handle)) = OutputStream::try_default() {
                    *stream_opt = Some(s);
                    *sink_opt = Sink::try_new(&handle).ok();
                    *handle_opt = Some(handle);
                    if let Some(snk) = sink_opt.as_ref() {
                        snk.set_volume(vol);
                        snk.set_speed(speed.get());
                    }
                }
            };

            let recreate_sink = |sink_opt: &mut Option<Sink>,
                                 handle_opt: &Option<OutputStreamHandle>,
                                 vol: f32| {
                if let Some(old) = sink_opt.take() {
                    old.stop();
                    drop(old);
                }
                if let Some(handle) = handle_opt.as_ref() {
                    if let Ok(fresh) = Sink::try_new(handle) {
                        fresh.set_volume(vol);
                        fresh.set_speed(speed.get());
                        *sink_opt = Some(fresh);
                    }
                }
            };

            let sync_snapshot = |sink_opt: &Option<Sink>,
                                 active_track: &Option<TrackItem>,
                                 duration_sec: u64,
                                 is_paused: &mut bool,
                                 start_time: &mut Option<Instant>,
                                 elapsed_before_pause: f64,
                                 volume: f32,
                                 last_error: &Option<String>| {
                let active = sink_opt
                    .as_ref()
                    .map(|s| !s.is_paused() && !s.empty())
                    .unwrap_or(false);
                if !active {
                    if let Ok(mut sp) = spectrum_24.lock() {
                        *sp = [0.0; 24];
                    }
                    if active_track.is_some()
                        && sink_opt.as_ref().map(|s| s.empty()).unwrap_or(true)
                    {
                        *is_paused = true;
                        *start_time = None;
                    }
                }

                let mut pos = elapsed_before_pause;
                if active {
                    if let Some(st) = *start_time {
                        pos += played(st);
                    }
                }
                if duration_sec > 0 {
                    pos = pos.min(duration_sec as f64);
                }

                if let Ok(mut guard) = thread_status.lock() {
                    guard.is_playing = active;
                    guard.has_track = active_track.is_some();
                    if let Some(t) = active_track {
                        guard.track_id = t.id.clone();
                        guard.title = t.title.clone();
                        guard.artist = t.artist.clone();
                        guard.source = t.source.as_str().to_string();
                        guard.path = t.path_or_url.clone();
                        guard.cover_art = t.cover_art.clone();
                    } else if !guard.is_loading {
                        guard.track_id.clear();
                        guard.title.clear();
                        guard.artist.clear();
                        guard.source.clear();
                        guard.path.clear();
                        guard.cover_art = None;
                    }
                    guard.position_sec = pos;
                    guard.duration_sec = duration_sec;
                    guard.volume = volume;
                    guard.last_error = last_error.clone();
                }
            };

            init_output(&mut sink, &mut _stream, &mut stream_handle, volume);

            loop {
                let tick = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                    match rx.recv_timeout(if fade.is_some() { FADE_TICK } else { TICK }) {
                        Ok(AudioCommand::PlayTrack { mut track, reply }) => {
                            if track.source == TrackSource::Local && track.cover_art.is_none() {
                                let clean = normalize_local_path(&track.path_or_url);
                                track.cover_art = crate::library_db::extract_local_cover_path(&clean);
                            }
                            resume_after_interruption = false;
                            if output_stale {
                                sink = None;
                                _stream = None;
                                stream_handle = None;
                                output_stale = false;
                            }
                            if stream_handle.is_none() {
                                init_output(&mut sink, &mut _stream, &mut stream_handle, volume);
                            }
                            if let Some(old_fade) = fade.take() {
                                old_fade.old_sink.stop();
                            }
                            fade_paused_at = None;
                            recreate_sink(&mut sink, &stream_handle, volume);
                            if let Ok(mut guard) = thread_status.lock() {
                                guard.is_loading = true;
                                guard.title = track.title.clone();
                                guard.artist = track.artist.clone();
                                guard.source = track.source.as_str().to_string();
                                guard.last_error = None;
                                guard.substitute_source = None;
                            }

                            // Đổi sang bài mới ngay để giao diện không quay về bài cũ khi tải lỗi.
                            let generation = load_generation.fetch_add(1, Ordering::SeqCst) + 1;
                            tracker.track_started();
                            recovery = None;
                            health = None;
                            last_heard_pos = -1.0;
                            last_heard_at = None;
                            stall_recoveries = 0;
                            let ahead = prefetch.take().filter(|p| p.is_for(&track));
                            if let Some(old) = adopted.take() {
                                let _ = old.reply.send(Err(SUPERSEDED.to_string()));
                            }
                            loading = true;
                            play_when_ready = true;
                            duration_sec = track.duration_secs;
                            active_track = Some(track.clone());
                            is_paused = true;
                            start_time = None;
                            elapsed_before_pause = 0.0;
                            last_error = None;
                            sync_snapshot(
                                &sink,
                                &active_track,
                                duration_sec,
                                &mut is_paused,
                                &mut start_time,
                                elapsed_before_pause,
                                volume,
                                &last_error,
                            );

                            match ahead.map(|p| (p.id, p.wanted, p.state)) {
                                Some((_, _, PrefetchState::Ready(prepared))) => {
                                    let _ = thread_sender.send(AudioCommand::TrackPrepared {
                                        generation,
                                        result: Ok(prepared),
                                        reply,
                                    });
                                }
                                Some((prefetch_id, wanted, PrefetchState::Loading)) => {
                                    adopted = Some(Adopted {
                                        prefetch_id,
                                        generation,
                                        reply,
                                        _wanted: wanted,
                                    });
                                }
                                Some((_, _, PrefetchState::Failed(_))) | None => {
                                    let wanted = Arc::clone(&load_generation);
                                    let done_tx = thread_sender.clone();
                                    spawn_prepare(
                                        track,
                                        0.0,
                                        &eq_params,
                                        &spectrum_24,
                                        move || wanted.load(Ordering::SeqCst) == generation,
                                        move |result| {
                                            let _ = done_tx.send(AudioCommand::TrackPrepared {
                                                generation,
                                                result,
                                                reply,
                                            });
                                        },
                                    );
                                }
                            }
                        }
                        Ok(AudioCommand::TrackPrepared {
                            generation,
                            result,
                            reply,
                        }) => {
                            if generation != load_generation.load(Ordering::SeqCst) {
                                let _ = reply.send(Err(SUPERSEDED.to_string()));
                            } else {
                                loading = false;
                                if let Ok(mut guard) = thread_status.lock() {
                                    guard.is_loading = false;
                                }
                                let output_lost =
                                    output_stale || crate::ios_support::audio_signal_pending();
                                let outcome = match (result, sink.as_ref()) {
                                    (Ok(prepared), Some(s)) if output_lost => {
                                        // Seeking a stopped audio unit blocks forever. Stay paused;
                                        // the track is reopened when the output comes back.
                                        duration_sec = prepared.duration_secs;
                                        health = prepared.health;
                                        s.pause();
                                        s.append(prepared.source);
                                        is_paused = true;
                                        resume_after_interruption |= play_when_ready;
                                        last_error = None;
                                        Ok(())
                                    }
                                    (Ok(prepared), Some(s)) => {
                                        if let Ok(mut guard) = thread_status.lock() {
                                            guard.substitute_source = prepared
                                                .substitute_source
                                                .as_ref()
                                                .map(|src| src.as_str().to_string());
                                        }
                                        duration_sec = prepared.duration_secs;
                                        health = prepared.health;
                                        s.set_volume(volume);
                                        s.append(prepared.source);
                                        // Khác nhau khi vừa tua trong lúc bài đang mở.
                                        if (elapsed_before_pause - prepared.started_at).abs() > 0.01
                                            && seek_sink(s, elapsed_before_pause).is_err()
                                        {
                                            elapsed_before_pause = 0.0;
                                        }
                                        if play_when_ready {
                                            s.play();
                                            start_time = Some(Instant::now());
                                        } else {
                                            s.pause();
                                        }
                                        is_paused = !play_when_ready;
                                        last_error = None;
                                        Ok(())
                                    }
                                    (Ok(_), None) => {
                                        Err(tr("Không khởi tạo được thiết bị âm thanh", "Couldn't start the audio device").to_string())
                                    }
                                    (Err(err), _) => Err(err),
                                };
                                if let Err(err) = &outcome {
                                    let delay = recovery
                                        .as_ref()
                                        .filter(|_| play_when_ready)
                                        .and_then(|r| RECOVERY_DELAYS.get(r.attempts));
                                    if let (Some(r), Some(delay)) = (recovery.as_mut(), delay) {
                                        r.attempts += 1;
                                        r.retry =
                                            Some(Instant::now() + Duration::from_secs(*delay));
                                        if let Ok(mut guard) = thread_status.lock() {
                                            guard.is_loading = true;
                                        }
                                    } else {
                                        last_error = Some(err.clone());
                                    }
                                }
                                sync_snapshot(
                                    &sink,
                                    &active_track,
                                    duration_sec,
                                    &mut is_paused,
                                    &mut start_time,
                                    elapsed_before_pause,
                                    volume,
                                    &last_error,
                                );
                                let _ = reply.send(outcome);
                            }
                        }
                        Ok(AudioCommand::PrefetchReady { id, result }) => {
                            if let Some(a) = adopted.take_if(|a| a.prefetch_id == id) {
                                let _ = thread_sender.send(AudioCommand::TrackPrepared {
                                    generation: a.generation,
                                    result,
                                    reply: a.reply,
                                });
                            } else if let Some(p) = prefetch.as_mut().filter(|p| p.id == id) {
                                p.state = match result {
                                    Ok(prepared) => PrefetchState::Ready(prepared),
                                    Err(_) => PrefetchState::Failed(Instant::now()),
                                };
                            }
                        }
                        Ok(AudioCommand::TogglePause { reply }) => {
                            let finished = !loading
                                && active_track.is_some()
                                && sink.as_ref().map(|s| s.empty()).unwrap_or(true);
                            if loading {
                                play_when_ready = !play_when_ready;
                            } else if let (true, Some(r)) = (finished, recovery.as_mut()) {
                                // Đang chờ nối lại thì bấm là dừng, đã dừng thì bấm là nối lại.
                                if r.retry.take().is_some() {
                                    if let Ok(mut guard) = thread_status.lock() {
                                        guard.is_loading = false;
                                    }
                                } else {
                                    r.attempts = 1;
                                    last_error = None;
                                    restore_playing = Some(true);
                                }
                            } else if finished {
                                if let Some(track) = active_track.clone() {
                                    if let Ok(mut guard) = thread_status.lock() {
                                        guard.is_loading = true;
                                    }
                                    let (play_tx, _play_rx) = channel();
                                    let _ = thread_sender.send(AudioCommand::PlayTrack {
                                        track,
                                        reply: play_tx,
                                    });
                                }
                            } else if output_stale && is_paused && active_track.is_some() {
                                restore_playing = Some(true);
                            } else if !is_paused
                                && active_track.is_some()
                                && last_heard_at
                                    .is_some_and(|at| at.elapsed() >= Duration::from_millis(1500))
                            {
                                // Đầu ra âm thanh đang bị treo: bấm Play 1 lần là mở lại output ngay.
                                stall_recoveries = 0;
                                restore_playing = Some(true);
                            } else if let Some(s) = &sink {
                                if active_track.is_some() && !s.empty() {
                                    if is_paused {
                                        s.play();
                                        if let Some(paused_at) = fade_paused_at.take() {
                                            let paused_for = paused_at.elapsed();
                                            if let Some(f) = fade.as_ref() {
                                                f.old_sink.play();
                                                if let Some(fm) = fade.as_mut() {
                                                    fm.started += paused_for;
                                                }
                                            }
                                        }
                                        is_paused = false;
                                        start_time = Some(Instant::now());
                                    } else {
                                        s.pause();
                                        if let Some(f) = fade.as_ref() {
                                            f.old_sink.pause();
                                            fade_paused_at = Some(Instant::now());
                                        } else {
                                            fade_paused_at = None;
                                        }
                                        is_paused = true;
                                        if let Some(st) = start_time.take() {
                                            elapsed_before_pause += played(st);
                                        }
                                    }
                                }
                            }
                            sync_snapshot(
                                &sink,
                                &active_track,
                                duration_sec,
                                &mut is_paused,
                                &mut start_time,
                                elapsed_before_pause,
                                volume,
                                &last_error,
                            );
                            let _ = reply.send(());
                        }
                        Ok(AudioCommand::Stop { reply }) => {
                            if let Some(old_fade) = fade.take() {
                                old_fade.old_sink.stop();
                            }
                            fade_paused_at = None;
                            recreate_sink(&mut sink, &stream_handle, volume);
                            load_generation.fetch_add(1, Ordering::SeqCst);
                            loading = false;
                            prefetch = None;
                            if let Some(old) = adopted.take() {
                                let _ = old.reply.send(Err(SUPERSEDED.to_string()));
                            }
                            if let Ok(mut guard) = thread_status.lock() {
                                guard.is_loading = false;
                            }
                            last_error = None;
                            active_track = None;
                            health = None;
                            recovery = None;
                            duration_sec = 0;
                            is_paused = false;
                            start_time = None;
                            elapsed_before_pause = 0.0;
                            if let Ok(mut sp) = spectrum_24.lock() {
                                *sp = [0.0; 24];
                            }
                            sync_snapshot(
                                &sink,
                                &active_track,
                                duration_sec,
                                &mut is_paused,
                                &mut start_time,
                                elapsed_before_pause,
                                volume,
                                &last_error,
                            );
                            let _ = reply.send(());
                        }
                        Ok(AudioCommand::SetVolume(v)) => {
                            volume = v.clamp(0.0, 1.0);
                            // Đang trộn hai bài thì vòng lặp tự tính âm lượng từng bài.
                            if let (Some(s), None) = (&sink, &fade) {
                                s.set_volume(volume);
                            }
                        }
                        Ok(AudioCommand::SetSpeed(value)) => {
                            // Chốt phần đã nghe theo tốc độ cũ trước khi đổi.
                            if let Some(st) = start_time.as_mut() {
                                elapsed_before_pause += played(*st);
                                *st = Instant::now();
                            }
                            speed.set(value);
                            for s in sink.iter().chain(fade.as_ref().map(|f| &f.old_sink)) {
                                s.set_speed(value);
                            }
                        }
                        Ok(AudioCommand::Seek(secs)) => {
                            if let Some(s) = &sink {
                                let target = if duration_sec > 0 {
                                    secs.min(duration_sec)
                                } else {
                                    secs
                                };
                                // Seeking a stopped audio unit blocks forever. While iOS holds
                                // the output, only remember the target; restoring seeks to it.
                                if !output_stale && !crate::ios_support::audio_signal_pending() {
                                    let _ = std::panic::catch_unwind(
                                        std::panic::AssertUnwindSafe(|| {
                                            let _ = seek_sink(s, target as f64);
                                        }),
                                    );
                                }
                                elapsed_before_pause = target as f64;
                                if !is_paused {
                                    start_time = Some(Instant::now());
                                }
                            }
                        }
                        Ok(AudioCommand::SetCrossfadeSecs(secs)) => {
                            crossfade_secs = secs.min(12);
                            if crossfade_secs == 0 {
                                if let Some(old_fade) = fade.take() {
                                    old_fade.old_sink.stop();
                                }
                                fade_paused_at = None;
                                if let Some(s) = &sink {
                                    s.set_volume(volume);
                                }
                            }
                        }
                        Ok(AudioCommand::TrackEnded { track_id }) => {
                            let still_current = active_track
                                .as_ref()
                                .map(|t| t.id == track_id)
                                .unwrap_or(false)
                                && sink.as_ref().map(|s| s.empty()).unwrap_or(false);
                            let sleep_now = still_current
                                && queue_state
                                    .lock()
                                    .is_ok_and(|q| tracker.stops_after(q.index, q.tracks.len()));
                            if sleep_now {
                                tracker.sleep_done();
                                let (reply, _reply_rx) = channel();
                                let _ = thread_sender.send(AudioCommand::Stop { reply });
                            } else if still_current {
                                // Dùng lại bài đã mở sẵn, kể cả khi phát ngẫu nhiên.
                                let next = queue_state.lock().ok().and_then(|mut q| {
                                    if !q.matches_current(&track_id) {
                                        return None;
                                    }
                                    let next_index = prefetch
                                        .as_ref()
                                        .filter(|p| p.matches(&q, &track_id))
                                        .map(|p| p.next_index)
                                        .or_else(|| q.next_index(random_seed()))?;
                                    q.index = next_index;
                                    q.upcoming = None;
                                    q.current_removed = false;
                                    q.removed_was_last = false;
                                    Some(q.tracks[next_index].clone())
                                });
                                match next {
                                    Some(track) => {
                                        let (reply_tx, _reply_rx) = channel();
                                        let _ = thread_sender.send(AudioCommand::PlayTrack {
                                            track,
                                            reply: reply_tx,
                                        });
                                    }
                                    None => {
                                        if let Ok(mut guard) = thread_status.lock() {
                                            guard.is_loading = false;
                                        }
                                    }
                                }
                            }
                        }
                        Err(RecvTimeoutError::Timeout) => {}
                        Err(RecvTimeoutError::Disconnected) => return false,
                    }

                    match crate::ios_support::take_audio_signal() {
                        Some(crate::ios_support::AudioSignal::Interrupted) => {
                            output_stale = true;
                            if loading && play_when_ready {
                                resume_after_interruption = true;
                                play_when_ready = false;
                            }
                            if active_track.is_some() && !is_paused {
                                resume_after_interruption = true;
                                if let Some(s) = &sink {
                                    s.pause();
                                }
                                if let Some(f) = fade.take() {
                                    f.old_sink.stop();
                                }
                                fade_paused_at = None;
                                is_paused = true;
                                if let Some(st) = start_time.take() {
                                    elapsed_before_pause += played(st);
                                }
                            }
                        }
                        Some(crate::ios_support::AudioSignal::Ended { should_resume }) => {
                            let was_playing = resume_after_interruption
                                || (active_track.is_some() && !is_paused);
                            restore_playing = Some(should_resume && was_playing);
                        }
                        None => {}
                    }

                    if let Some(r) = recovery.as_mut() {
                        if r.retry.take_if(|at| Instant::now() >= *at).is_some() {
                            restore_playing = Some(true);
                        } else if !is_paused && health.as_ref().is_some_and(|h| {
                            (h.position() - r.at).abs() > RECOVERED_AFTER_SECS
                        }) {
                            recovery = None;
                        }
                    }

                    if let (Some(h), Some(st), false) = (&health, start_time.as_mut(), is_paused) {
                        let heard = h.position();
                        if elapsed_before_pause + played(*st) - heard > CLOCK_DRIFT_SECS {
                            elapsed_before_pause = heard;
                            *st = Instant::now();
                        }
                        if (heard - last_heard_pos).abs() > 0.05 {
                            last_heard_pos = heard;
                            last_heard_at = Some(Instant::now());
                            stall_recoveries = 0;
                        } else if let Some(since) = last_heard_at {
                            if !loading
                                && restore_playing.is_none()
                                && stall_recoveries < 3
                                && since.elapsed() >= Duration::from_secs(5)
                            {
                                // Đầu ra âm thanh đứng yên quá 5 giây dù vẫn báo đang phát:
                                // tự khởi tạo lại output & nối tiếp đúng giây đang nghe.
                                stall_recoveries += 1;
                                elapsed_before_pause = heard;
                                last_heard_at = None;
                                restore_playing = Some(true);
                            }
                        } else {
                            last_heard_pos = heard;
                            last_heard_at = Some(Instant::now());
                        }
                    } else {
                        last_heard_at = None;
                    }

                    if let Some(play) = restore_playing.take() {
                        // The old audio unit stays stopped after an interruption, so
                        // open a new output and continue from the same position.
                        output_stale = false;
                        resume_after_interruption = false;
                        last_heard_pos = -1.0;
                        last_heard_at = None;
                        if let Some(st) = start_time.take() {
                            elapsed_before_pause += played(st);
                        }
                        fade = None;
                        fade_paused_at = None;
                        sink = None;
                        _stream = None;
                        stream_handle = None;
                        init_output(&mut sink, &mut _stream, &mut stream_handle, volume);
                        prefetch = None;
                        if loading {
                            // Bài đang tải sẽ tự gắn vào đầu ra mới khi tải xong.
                            play_when_ready = play;
                        } else if let (Some(track), true) = (active_track.clone(), sink.is_some()) {
                            if track.source == TrackSource::YouTube {
                                sources::youtube::forget_youtube_stream(&track.path_or_url);
                            }
                            let generation = load_generation.fetch_add(1, Ordering::SeqCst) + 1;
                            loading = true;
                            play_when_ready = play;
                            is_paused = true;
                            if let Ok(mut guard) = thread_status.lock() {
                                guard.is_loading = true;
                            }
                            let (reply, _reply_rx) = channel();
                            let wanted = Arc::clone(&load_generation);
                            let done_tx = thread_sender.clone();
                            spawn_prepare(
                                track,
                                elapsed_before_pause,
                                &eq_params,
                                &spectrum_24,
                                move || wanted.load(Ordering::SeqCst) == generation,
                                move |result| {
                                    let _ = done_tx.send(AudioCommand::TrackPrepared {
                                        generation,
                                        result,
                                        reply,
                                    });
                                },
                            );
                        } else {
                            is_paused = true;
                        }
                    }

                    let fade_done = fade
                        .as_ref()
                        .is_some_and(|f| {
                            !is_paused && f.started.elapsed().as_secs_f64() >= f.duration_secs
                        });
                    if fade_done {
                        if let Some(old_fade) = fade.take() {
                            old_fade.old_sink.stop();
                        }
                        fade_paused_at = None;
                        if let Some(s) = &sink {
                            s.set_volume(volume);
                        }
                    } else if fade.is_some() && !is_paused {
                        if let Some(f) = fade.as_ref() {
                            let progress = (f.started.elapsed().as_secs_f64()
                                / f.duration_secs)
                                .clamp(0.0, 1.0) as f32;
                            let angle = progress * std::f32::consts::FRAC_PI_2;
                            f.old_sink.set_volume(volume * angle.cos());
                            if let Some(s) = &sink {
                                s.set_volume(volume * angle.sin());
                            }
                        }
                    }

                    if tracker.sleep_time_reached(Instant::now()) {
                        tracker.sleep_done();
                        let (reply, _reply_rx) = channel();
                        let _ = thread_sender.send(AudioCommand::Stop { reply });
                    }

                    let current_id = active_track
                        .as_ref()
                        .map(|t| t.id.clone())
                        .unwrap_or_default();
                    let keeps_going = active_track.is_some()
                        && !queue_state
                            .lock()
                            .is_ok_and(|q| tracker.stops_after(q.index, q.tracks.len()));
                    if fade.is_none() && !loading && !is_paused && keeps_going {
                        let cf = crossfade_secs as f64;
                        let pos = elapsed_before_pause
                            + start_time
                                .map(|st| played(st))
                                .unwrap_or(0.0);
                        // Tính theo thời gian nghe thật: phát nhanh thì bài hết sớm hơn.
                        let rate = f64::from(speed.get());
                        let remaining = if duration_sec > 0 {
                            (duration_sec as f64 - pos).max(0.0) / rate
                        } else {
                            f64::INFINITY
                        };

                        let stale = prefetch.as_ref().is_some_and(|p| {
                            let retry = matches!(p.state, PrefetchState::Failed(at)
                                if at.elapsed() >= PREFETCH_RETRY);
                            retry
                                || !queue_state.lock().is_ok_and(|q| p.matches(&q, &current_id))
                        });
                        if stale {
                            prefetch = None;
                        }

                        if prefetch.is_none() {
                            let near_end = remaining <= cf + PREFETCH_LEAD_SECS;
                            let chosen = queue_state.lock().ok().and_then(|mut q| {
                                if !q.matches_current(&current_id) {
                                    return None;
                                }
                                let index = q.next_index(shuffle_seed)?;
                                let track = q.tracks[index].clone();
                                let early = pos >= PREFETCH_AFTER_SECS
                                    && track.duration_secs <= PREFETCH_LONG_TRACK_SECS;
                                if !near_end && !early {
                                    return None;
                                }
                                q.upcoming = q.shuffle.then(|| (index, track.id.clone()));
                                Some((
                                    index,
                                    track,
                                    q.shuffle,
                                    q.repeat_mode.clone(),
                                    q.current_removed,
                                ))
                            });
                            if let Some((
                                next_index,
                                mut next_track,
                                shuffle,
                                repeat_mode,
                                current_removed,
                            )) = chosen
                            {
                                if next_track.source == TrackSource::Local
                                    && next_track.cover_art.is_none()
                                {
                                    next_track.cover_art = crate::library_db::extract_local_cover_path(
                                        &normalize_local_path(&next_track.path_or_url),
                                    );
                                }
                                shuffle_seed = random_seed();
                                prefetch_seq += 1;
                                let id = prefetch_seq;
                                let done_tx = thread_sender.clone();
                                let wanted = Wanted(Arc::new(AtomicBool::new(true)));
                                let still_wanted = Arc::clone(&wanted.0);
                                spawn_prepare(
                                    next_track.clone(),
                                    0.0,
                                    &eq_params,
                                    &spectrum_24,
                                    move || still_wanted.load(Ordering::SeqCst),
                                    move |result| {
                                        let _ = done_tx
                                            .send(AudioCommand::PrefetchReady { id, result });
                                    },
                                );
                                prefetch = Some(Prefetch {
                                    id,
                                    current_id: current_id.clone(),
                                    current_removed,
                                    next_index,
                                    next_track,
                                    shuffle,
                                    repeat_mode,
                                    wanted,
                                    state: PrefetchState::Loading,
                                });
                            }
                        }

                        let due = crossfade_secs > 0
                            && duration_sec as f64 / rate > cf * 1.5
                            && remaining <= cf
                            && remaining >= MIN_CROSSFADE_SECS;
                        let ready = prefetch
                            .take_if(|p| due && matches!(p.state, PrefetchState::Ready(_)));
                        if let Some(p) = ready {
                            let new_sink =
                                stream_handle.as_ref().and_then(|h| Sink::try_new(h).ok());
                            if let (Some(new_sink), PrefetchState::Ready(prepared)) =
                                (new_sink, p.state)
                            {
                                if let Ok(mut q) = queue_state.lock() {
                                    q.index = p.next_index;
                                    q.upcoming = None;
                                    q.current_removed = false;
                                    q.removed_was_last = false;
                                }
                                new_sink.set_volume(0.0);
                                new_sink.set_speed(speed.get());
                                new_sink.append(prepared.source);
                                new_sink.play();
                                if let Some(old_sink) = sink.take() {
                                    fade = Some(FadeState {
                                        old_sink,
                                        started: Instant::now(),
                                        // Bài sau xong trễ thì trộn trong phần còn lại.
                                        duration_secs: remaining.min(cf),
                                    });
                                }
                                sink = Some(new_sink);
                                active_track = Some(p.next_track);
                                tracker.track_started();
                                if let Ok(mut guard) = thread_status.lock() {
                                    guard.substitute_source = prepared
                                        .substitute_source
                                        .as_ref()
                                        .map(|src| src.as_str().to_string());
                                }
                                duration_sec = prepared.duration_secs;
                                health = prepared.health;
                                recovery = None;
                                start_time = Some(Instant::now());
                                elapsed_before_pause = 0.0;
                                is_paused = false;
                                last_error = None;
                            }
                        }
                    }

                    if active_track.is_some()
                        && !loading
                        && !is_paused
                        && sink.as_ref().map(|s| s.empty()).unwrap_or(false)
                    {
                        let cut_at = health
                            .as_ref()
                            .filter(|h| h.broken.load(Ordering::Relaxed))
                            .map(|h| h.position())
                            .filter(|at| {
                                duration_sec == 0 || at + CUT_SHORT_SECS < duration_sec as f64
                            });
                        if let (Some(at), Some(track)) = (cut_at, active_track.as_ref()) {
                            if track.source == TrackSource::YouTube {
                                sources::youtube::forget_youtube_stream(&track.path_or_url);
                            }
                            let attempts = recovery.as_ref().map_or(0, |r| r.attempts);
                            let delay = RECOVERY_DELAYS.get(attempts);
                            recovery = Some(Recovery {
                                attempts: attempts + 1,
                                at,
                                retry: delay.map(|s| Instant::now() + Duration::from_secs(*s)),
                            });
                            elapsed_before_pause = at;
                            start_time = None;
                            is_paused = true;
                            if delay.is_none() {
                                last_error = Some(connection_lost());
                            }
                            if let Ok(mut guard) = thread_status.lock() {
                                guard.is_loading = delay.is_some();
                            }
                        } else if let Some(track) = active_track.as_ref() {
                            recovery = None;
                            if let Ok(mut guard) = thread_status.lock() {
                                guard.is_loading = true;
                            }
                            let _ = thread_sender.send(AudioCommand::TrackEnded {
                                track_id: track.id.clone(),
                            });
                        }
                    }

                    sync_snapshot(
                        &sink,
                        &active_track,
                        duration_sec,
                        &mut is_paused,
                        &mut start_time,
                        elapsed_before_pause,
                        volume,
                        &last_error,
                    );
                    tracker.observe(
                        compose_snapshot(&thread_status, &queue_state, &eq_params, &spectrum_24),
                        active_track.as_ref(),
                        Instant::now(),
                    );
                    true
                }));

                match tick {
                    Ok(true) => {}
                    Ok(false) => break,
                    Err(_) => {
                        sink = None;
                        _stream = None;
                        stream_handle = None;
                        init_output(&mut sink, &mut _stream, &mut stream_handle, volume);
                        // Đầu ra mới còn trống, đừng để bị hiểu là bài đã hết.
                        if active_track.is_some() && !loading && !is_paused {
                            is_paused = true;
                            restore_playing = Some(true);
                        }
                    }
                }
            }
        });
    }

    fn send(&self, cmd: AudioCommand) {
        if let Ok(tx) = self.sender.lock() {
            let _ = tx.send(cmd);
        }
    }

    pub fn play_track(&self, track: TrackItem) -> Result<(), String> {
        let (tx, rx) = channel();
        self.send(AudioCommand::PlayTrack { track, reply: tx });
        match rx.recv_timeout(Duration::from_secs(65)) {
            Ok(Err(err)) if err == SUPERSEDED => Ok(()),
            Ok(result) => result,
            Err(_) => Err(tr("Tải bài quá lâu, kiểm tra mạng rồi thử lại", "The song took too long to load. Check your connection and try again").to_string()),
        }
    }

    pub fn play_local(&self, path: String, title: String, artist: String) -> Result<(), String> {
        self.play_track(TrackItem {
            id: format!("loc_{}", path.to_lowercase()),
            title,
            artist,
            album: "LOCAL".to_string(),
            duration_secs: 0,
            path_or_url: path,
            cover_art: None,
            source: TrackSource::Local,
            file_size_bytes: None,
        })
    }

    pub fn set_queue_and_play(
        &self,
        tracks: Vec<TrackItem>,
        start_index: usize,
    ) -> Result<PlaybackSnapshot, String> {
        if tracks.is_empty() {
            return Err(tr("Danh sách phát trống", "The playlist is empty").to_string());
        }
        let idx = start_index.min(tracks.len() - 1);
        let target = tracks[idx].clone();
        if let Ok(mut q) = self.queue_state.lock() {
            q.tracks = tracks;
            q.index = idx;
            q.upcoming = None;
            q.current_removed = false;
            q.removed_was_last = false;
        }
        self.play_track(target)?;
        Ok(self.snapshot())
    }

    pub fn get_queue(&self) -> Vec<TrackItem> {
        self.queue_state
            .lock()
            .map(|q| q.tracks.clone())
            .unwrap_or_default()
    }

    pub fn remove_from_queue(&self, index: usize) -> PlaybackSnapshot {
        if let Ok(mut q) = self.queue_state.lock() {
            if index < q.tracks.len() {
                q.tracks.remove(index);
                q.upcoming = None;
                if q.tracks.is_empty() {
                    q.index = 0;
                    q.current_removed = true;
                    q.removed_was_last = true;
                } else if !q.current_removed && index == q.index {
                    q.current_removed = true;
                    if index >= q.tracks.len() {
                        q.index = 0;
                        q.removed_was_last = true;
                    } else {
                        q.index = index;
                        q.removed_was_last = false;
                    }
                } else if q.current_removed {
                    if !q.removed_was_last {
                        if index < q.index {
                            q.index = q.index.saturating_sub(1);
                        } else if index == q.index && q.index >= q.tracks.len() {
                            q.index = 0;
                            q.removed_was_last = true;
                        }
                    }
                } else if q.index >= q.tracks.len() {
                    q.index = q.tracks.len() - 1;
                } else if index < q.index {
                    q.index = q.index.saturating_sub(1);
                }
            }
        }
        self.snapshot()
    }

    pub fn append_to_queue(&self, track: TrackItem) -> PlaybackSnapshot {
        if let Ok(mut q) = self.queue_state.lock() {
            if !q.tracks.iter().any(|t| t.id == track.id) {
                q.tracks.push(track);
                if q.current_removed && q.removed_was_last {
                    q.index = q.tracks.len() - 1;
                    q.removed_was_last = false;
                }
            }
        }
        self.snapshot()
    }

    pub fn move_queue_item(&self, from: usize, to: usize) -> PlaybackSnapshot {
        if let Ok(mut q) = self.queue_state.lock() {
            if from < q.tracks.len() && !q.tracks.is_empty() {
                let active_id = q.tracks.get(q.index).map(|t| t.id.clone());
                let item = q.tracks.remove(from);
                let insert = to.min(q.tracks.len());
                q.tracks.insert(insert, item);
                if let Some(id) = active_id {
                    q.index = q
                        .tracks
                        .iter()
                        .position(|t| t.id == id)
                        .unwrap_or_else(|| q.index.min(q.tracks.len().saturating_sub(1)));
                }
            }
        }
        self.snapshot()
    }

    pub fn cycle_repeat_mode(&self) -> PlaybackSnapshot {
        if let Ok(mut q) = self.queue_state.lock() {
            q.repeat_mode = match q.repeat_mode.as_str() {
                "all" => "one".to_string(),
                "one" => "off".to_string(),
                _ => "all".to_string(),
            };
        }
        self.snapshot()
    }

    pub fn toggle_shuffle(&self) -> PlaybackSnapshot {
        if let Ok(mut q) = self.queue_state.lock() {
            q.shuffle = !q.shuffle;
        }
        self.snapshot()
    }

    pub fn next_track(&self) -> Result<PlaybackSnapshot, String> {
        let target = {
            let mut q = self
                .queue_state
                .lock()
                .map_err(|_| "Queue lock poisoned".to_string())?;
            if q.tracks.is_empty() {
                return Err(tr("Hàng chờ đang trống", "The queue is empty").to_string());
            }
            let upcoming = q.take_upcoming();
            q.index = if let (true, Some(index)) = (q.shuffle, upcoming) {
                index
            } else if q.current_removed {
                if q.shuffle {
                    (random_seed() % q.tracks.len() as u64) as usize
                } else if q.removed_was_last {
                    0
                } else {
                    q.index.min(q.tracks.len() - 1)
                }
            } else if q.shuffle && q.tracks.len() > 1 {
                next_auto_index(q.tracks.len(), q.index, "all", true, random_seed())
                    .unwrap_or((q.index + 1) % q.tracks.len())
            } else {
                (q.index + 1) % q.tracks.len()
            };
            q.current_removed = false;
            q.removed_was_last = false;
            q.tracks[q.index].clone()
        };
        self.play_track(target)?;
        Ok(self.snapshot())
    }

    pub fn prev_track(&self) -> Result<PlaybackSnapshot, String> {
        let target = {
            let mut q = self
                .queue_state
                .lock()
                .map_err(|_| "Queue lock poisoned".to_string())?;
            if q.tracks.is_empty() {
                return Err(tr("Hàng chờ đang trống", "The queue is empty").to_string());
            }
            q.index = if q.index == 0 {
                q.tracks.len() - 1
            } else {
                q.index - 1
            };
            q.upcoming = None;
            q.current_removed = false;
            q.removed_was_last = false;
            q.tracks[q.index].clone()
        };
        self.play_track(target)?;
        Ok(self.snapshot())
    }

    pub fn seek(&self, position_secs: u64) -> PlaybackSnapshot {
        self.send(AudioCommand::Seek(position_secs));
        if let Ok(mut guard) = self.status.lock() {
            guard.position_sec = position_secs as f64;
        }
        self.snapshot()
    }

    pub fn toggle_pause(&self) -> PlaybackSnapshot {
        let (tx, rx) = channel();
        self.send(AudioCommand::TogglePause { reply: tx });
        let _ = rx.recv_timeout(Duration::from_secs(2));
        self.snapshot()
    }

    pub fn stop(&self) -> PlaybackSnapshot {
        let (tx, rx) = channel();
        self.send(AudioCommand::Stop { reply: tx });
        let _ = rx.recv_timeout(Duration::from_secs(2));
        self.snapshot()
    }

    pub fn set_volume(&self, volume: f32) -> PlaybackSnapshot {
        self.send(AudioCommand::SetVolume(volume.clamp(0.0, 1.0)));
        if let Ok(mut guard) = self.status.lock() {
            guard.volume = volume.clamp(0.0, 1.0);
        }
        self.snapshot()
    }

    pub fn set_speed(&self, speed: f32) -> PlaybackSnapshot {
        let speed = speed.clamp(0.5, 2.0);
        self.send(AudioCommand::SetSpeed(speed));
        if let Ok(mut guard) = self.status.lock() {
            guard.speed = speed;
        }
        self.snapshot()
    }

    pub fn set_crossfade_secs(&self, secs: u32) {
        self.send(AudioCommand::SetCrossfadeSecs(secs.min(12)));
    }

    pub fn set_eq_10_bands(
        &self,
        enabled: bool,
        gains: &[f32],
        vocal_cut: bool,
    ) -> PlaybackSnapshot {
        if let Ok(mut guard) = self.eq_params.lock() {
            guard.enabled = enabled;
            guard.vocal_cut = vocal_cut;
            for (dst, src) in guard.gains.iter_mut().zip(gains.iter()) {
                *dst = src.clamp(-15.0, 15.0);
            }
            guard.version = guard.version.wrapping_add(1);
        }
        self.snapshot()
    }

    pub fn set_preamp_and_3d(&self, preamp_db: f32, spatial_3d: bool) -> PlaybackSnapshot {
        if let Ok(mut guard) = self.eq_params.lock() {
            guard.preamp_db = preamp_db.clamp(-12.0, 12.0);
            guard.spatial_3d = spatial_3d;
            guard.version = guard.version.wrapping_add(1);
        }
        self.snapshot()
    }

    pub fn set_eq_band(&self, index: usize, gain_db: f32) -> PlaybackSnapshot {
        if index < 10 {
            if let Ok(mut guard) = self.eq_params.lock() {
                guard.gains[index] = gain_db.clamp(-15.0, 15.0);
                guard.version = guard.version.wrapping_add(1);
            }
        }
        self.snapshot()
    }

    pub fn set_quick_eq(
        &self,
        enabled: bool,
        bass_db: f32,
        mid_db: f32,
        treble_db: f32,
    ) -> PlaybackSnapshot {
        let b = bass_db.clamp(-15.0, 15.0);
        let m = mid_db.clamp(-15.0, 15.0);
        let t = treble_db.clamp(-15.0, 15.0);
        if let Ok(mut guard) = self.eq_params.lock() {
            guard.enabled = enabled;
            for i in 0..=2 {
                guard.gains[i] = b;
            }
            for i in 3..=6 {
                guard.gains[i] = m;
            }
            for i in 7..=9 {
                guard.gains[i] = t;
            }
            guard.version = guard.version.wrapping_add(1);
        }
        self.snapshot()
    }

    pub fn reset_eq(&self) -> PlaybackSnapshot {
        if let Ok(mut guard) = self.eq_params.lock() {
            guard.gains = [0.0; 10];
            guard.vocal_cut = false;
            guard.preamp_db = 0.0;
            guard.spatial_3d = false;
            guard.version = guard.version.wrapping_add(1);
        }
        self.snapshot()
    }

    pub fn snapshot(&self) -> PlaybackSnapshot {
        compose_snapshot(
            &self.status,
            &self.queue_state,
            &self.eq_params,
            &self.spectrum_24,
        )
    }

    /// Phổ âm lúc này, để hình sóng tự lấy theo nhịp vẽ của nó.
    pub fn spectrum(&self) -> Vec<f32> {
        self.spectrum_24
            .lock()
            .map(|bins| bins.to_vec())
            .unwrap_or_default()
    }

    pub fn tracker(&self) -> &PlaybackTracker {
        &self.tracker
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    fn write_test_wav(path: &std::path::Path, duration_secs: u32) {
        let sample_rate = 44_100u32;
        let channels = 2u16;
        let bits_per_sample = 16u16;
        let num_samples = sample_rate * duration_secs * channels as u32;
        let data_size = num_samples * (bits_per_sample as u32 / 8);
        let riff_size = 36 + data_size;

        let mut f = File::create(path).expect("create test wav");
        f.write_all(b"RIFF").unwrap();
        f.write_all(&riff_size.to_le_bytes()).unwrap();
        f.write_all(b"WAVE").unwrap();
        f.write_all(b"fmt ").unwrap();
        f.write_all(&16u32.to_le_bytes()).unwrap();
        f.write_all(&1u16.to_le_bytes()).unwrap();
        f.write_all(&channels.to_le_bytes()).unwrap();
        f.write_all(&sample_rate.to_le_bytes()).unwrap();
        let byte_rate = sample_rate * channels as u32 * (bits_per_sample as u32 / 8);
        f.write_all(&byte_rate.to_le_bytes()).unwrap();
        let block_align = channels * (bits_per_sample / 8);
        f.write_all(&block_align.to_le_bytes()).unwrap();
        f.write_all(&bits_per_sample.to_le_bytes()).unwrap();
        f.write_all(b"data").unwrap();
        f.write_all(&data_size.to_le_bytes()).unwrap();
        let silence = vec![0u8; data_size as usize];
        f.write_all(&silence).unwrap();
    }

    fn wait_for_snapshot(
        engine: &AudioEngine,
        timeout: Duration,
        predicate: impl Fn(&PlaybackSnapshot) -> bool,
    ) -> Option<PlaybackSnapshot> {
        let started = Instant::now();
        loop {
            let snap = engine.snapshot();
            if predicate(&snap) {
                return Some(snap);
            }
            if started.elapsed() >= timeout {
                return None;
            }
            thread::sleep(Duration::from_millis(40));
        }
    }

    #[test]
    fn auto_advance_checks_repeat_and_shuffle_rules() {
        assert_eq!(next_auto_index(0, 0, "all", false, 0), None);
        assert_eq!(next_auto_index(3, 0, "all", false, 0), Some(1));
        assert_eq!(next_auto_index(3, 2, "all", false, 0), Some(0));
        assert_eq!(next_auto_index(3, 1, "one", false, 0), Some(1));
        assert_eq!(next_auto_index(3, 0, "off", false, 0), Some(1));
        assert_eq!(next_auto_index(3, 2, "off", false, 0), None);
        let shuffled = next_auto_index(4, 1, "all", true, 7).expect("shuffle next");
        assert_ne!(shuffled, 1);
        assert_eq!(next_auto_index(4, 1, "all", true, 7), Some(shuffled));
        assert_eq!(next_auto_index(1, 0, "one", false, 0), Some(0));
    }

    #[test]
    fn auto_advances_queue_wraps_and_stops_when_repeat_off() {
        let dir = std::env::temp_dir().join(format!("ferrum_auto_advance_test_{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let wav1 = dir.join("track1.wav");
        let wav2 = dir.join("track2.wav");
        write_test_wav(&wav1, 1);
        write_test_wav(&wav2, 1);

        let make_track = |id: &str, path: &std::path::Path| TrackItem {
            id: id.to_string(),
            title: id.to_string(),
            artist: "Tester".to_string(),
            album: "Test".to_string(),
            duration_secs: 1,
            path_or_url: path.to_string_lossy().to_string(),
            cover_art: None,
            source: TrackSource::Local,
            file_size_bytes: None,
        };
        let tracks = vec![
            make_track("loc_auto_1", &wav1),
            make_track("loc_auto_2", &wav2),
        ];

        let engine = AudioEngine::new();
        engine.set_queue_and_play(tracks, 0).expect("play first");

        let second = wait_for_snapshot(&engine, Duration::from_secs(6), |s| {
            s.track_id == "loc_auto_2" && s.is_playing
        })
        .expect("auto-advance to second track");
        assert_eq!(second.queue_index, 1);

        let wrapped = wait_for_snapshot(&engine, Duration::from_secs(6), |s| {
            s.track_id == "loc_auto_1" && s.is_playing
        })
        .expect("wrap back to first track with repeat all");
        assert_eq!(wrapped.queue_index, 0);

        // all -> one -> off
        engine.cycle_repeat_mode();
        engine.cycle_repeat_mode();
        let ended = wait_for_snapshot(&engine, Duration::from_secs(8), |s| {
            !s.is_playing && s.track_id == "loc_auto_2"
        })
        .expect("stop at end of queue with repeat off");
        assert_eq!(ended.queue_index, 1);
        thread::sleep(Duration::from_millis(300));
        let still_ended = engine.snapshot();
        assert!(!still_ended.is_playing);
        assert_eq!(still_ended.track_id, "loc_auto_2");

        // Pressing play after a natural end restarts the finished track.
        let snap = engine.toggle_pause();
        assert!(snap.has_track);
        let restarted = wait_for_snapshot(&engine, Duration::from_secs(4), |s| {
            s.is_playing && s.track_id == "loc_auto_2"
        })
        .expect("toggle pause restarts finished track");
        assert!(restarted.has_track);

        engine.stop();
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn mp4_stream_opens_before_the_whole_file_arrives_and_still_seeks() {
        let file = include_bytes!("../testdata/fragmented.m4a");
        let head = 12 * 1024;
        assert_eq!(mp4_index_comes_first(&file[..head]), Some(true));
        let shared = Arc::new((
            Mutex::new(StreamBuf {
                data: file[..head].to_vec(),
                total_len: Some(file.len() as u64),
                finished: false,
                error: None,
            }),
            Condvar::new(),
        ));
        let reader = ProgressiveStreamReader::new(Arc::clone(&shared), Arc::default());
        let (tx, rx) = channel();
        thread::spawn(move || {
            let _ = tx.send(SymphoniaStreamSource::new(reader, Some("m4a")));
        });
        let mut source = rx
            .recv_timeout(Duration::from_secs(3))
            .expect("open without waiting for the rest")
            .expect("decode");
        assert_eq!(source.by_ref().take(22_050).count(), 22_050);

        {
            let mut buf = shared.0.lock().unwrap();
            buf.data = file.to_vec();
            buf.finished = true;
        }
        shared.1.notify_all();
        let mut seconds_left_after = |secs: u64| {
            source.try_seek(Duration::from_secs(secs)).expect("seek");
            source.by_ref().count() as f64 / 22_050.0
        };
        assert!((seconds_left_after(10) - 2.0).abs() < 0.3);
        assert!((seconds_left_after(1) - 11.0).abs() < 0.3);
    }

    #[test]
    fn a_song_split_into_parts_plays_and_seeks() {
        use std::io::Write;
        // Phần đầu và từng cặp moof + mdat, không có mục lục đoạn như HLS thật.
        let file = include_bytes!("../testdata/fragmented.m4a");
        let cuts = [825, 7_294, 13_762, 20_163, 26_577, 32_998, 39_006];
        let mut bodies = vec![file[..713].to_vec()];
        bodies.extend(cuts.windows(2).map(|cut| file[cut[0]..cut[1]].to_vec()));

        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let address = listener.local_addr().unwrap();
        thread::spawn(move || {
            let mut dropped = false;
            for mut conn in listener.incoming().flatten() {
                let mut request = [0; 2048];
                let n = conn.read(&mut request).unwrap_or(0);
                let request = String::from_utf8_lossy(&request[..n]).to_string();
                let path = request.split_whitespace().nth(1).unwrap_or("");
                let body = match path.trim_start_matches('/').parse::<usize>() {
                    // Một đoạn bị đứt lần đầu thì phải được tải lại.
                    Ok(3) if !dropped => {
                        dropped = true;
                        continue;
                    }
                    Ok(index) => bodies[index].clone(),
                    Err(_) => {
                        let parts: String = (1..bodies.len()).map(|i| format!("#EXTINF:2,\n{i}\n")).collect();
                        format!("#EXTM3U\n#EXT-X-MAP:URI=\"0\"\n{parts}#EXT-X-ENDLIST\n").into_bytes()
                    }
                };
                let head = format!("HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n", body.len());
                let _ = conn.write_all(head.as_bytes());
                let _ = conn.write_all(&body);
            }
        });

        let shared = Arc::new((
            Mutex::new(StreamBuf { data: Vec::new(), total_len: None, finished: false, error: None }),
            Condvar::new(),
        ));
        let reader = ProgressiveStreamReader::new(Arc::clone(&shared), Arc::default());
        thread::spawn(move || {
            let rt = tokio::runtime::Builder::new_current_thread().enable_all().build().unwrap();
            rt.block_on(async {
                let client = reqwest::Client::new();
                let url = format!("http://{address}/list");
                let parts = sources::hls::open_playlist(&client, &url).await.unwrap();
                download_parts(&client, &parts, &shared, &AtomicBool::new(false)).await;
            });
        });
        let mut source = SymphoniaStreamSource::new(reader, None).expect("open");
        let mut seconds_left_after = |secs: u64| {
            source.try_seek(Duration::from_secs(secs)).expect("seek");
            source.by_ref().count() as f64 / 22_050.0
        };
        assert!((seconds_left_after(0) - 12.0).abs() < 0.3);
        assert!((seconds_left_after(10) - 2.0).abs() < 0.3);
        assert!((seconds_left_after(1) - 11.0).abs() < 0.3);
    }

    /// Máy chủ nhạc đứt giữa chừng ở những lượt tải mà `cut` trả về số byte.
    fn flaky_server(
        file: std::path::PathBuf,
        cut: impl Fn(usize) -> Option<usize> + Send + 'static,
    ) -> String {
        use std::io::Write;
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let url = format!("http://{}/song.wav", listener.local_addr().unwrap());
        thread::spawn(move || {
            let body = std::fs::read(file).unwrap();
            for (request, conn) in listener.incoming().enumerate() {
                let Ok(mut conn) = conn else { continue };
                let _ = conn.read(&mut [0; 4096]);
                let end = cut(request).unwrap_or(body.len());
                let head = format!("HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n", body.len());
                let _ = conn.write_all(head.as_bytes());
                let _ = conn.write_all(&body[..end]);
            }
        });
        url
    }

    fn online(url: String, id: &str, secs: u64) -> TrackItem {
        TrackItem {
            id: id.to_string(),
            title: id.to_string(),
            artist: "Tester".to_string(),
            album: "Test".to_string(),
            duration_secs: secs,
            path_or_url: url,
            cover_art: None,
            source: TrackSource::Audius,
            file_size_bytes: None,
        }
    }

    #[test]
    fn a_dropped_connection_resumes_the_song_instead_of_skipping_it() {
        let dir = std::env::temp_dir().join(format!("ferrum_drop_test_{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let file = dir.join("song.wav");
        write_test_wav(&file, 6);
        let size = std::fs::metadata(&file).unwrap().len() as usize;
        // Lượt đầu chỉ gửi được một phần ba bài, tức hai giây.
        let url = flaky_server(file, move |request| (request == 0).then_some(size / 3));

        let engine = AudioEngine::new();
        let tracks = vec![online(url, "drop_1", 6), wav_track(&dir, "drop_2", 4)];
        let started = Instant::now();
        engine.set_queue_and_play(tracks, 0).expect("play");
        let mut furthest = 0.0f64;
        while started.elapsed() < Duration::from_millis(4500) {
            let snap = engine.snapshot();
            assert_eq!(snap.track_id, "drop_1", "skipped after {:?}", started.elapsed());
            // Loa giả có thể khởi động trễ, đồng hồ được chỉnh lại tối đa chừng này.
            assert!(snap.position_sec + CLOCK_DRIFT_SECS + 0.3 > furthest, "restarted: {} after {furthest}", snap.position_sec);
            furthest = furthest.max(snap.position_sec);
            thread::sleep(Duration::from_millis(50));
        }
        assert!(furthest > 2.5, "{furthest}");
        wait_for_snapshot(&engine, Duration::from_secs(12), |s| {
            s.track_id == "drop_2" && s.is_playing
        })
        .expect("next song only after the whole song played");
        assert!(started.elapsed() > Duration::from_millis(5700));

        engine.stop();
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_song_that_keeps_dropping_waits_and_can_be_paused() {
        let dir = std::env::temp_dir().join(format!("ferrum_dead_test_{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let file = dir.join("song.wav");
        write_test_wav(&file, 6);
        let size = std::fs::metadata(&file).unwrap().len() as usize;
        let url = flaky_server(file, move |_| Some(size / 3));

        let engine = AudioEngine::new();
        let tracks = vec![online(url, "dead_1", 6), wav_track(&dir, "dead_2", 4)];
        engine.set_queue_and_play(tracks, 0).expect("play");
        let waiting = wait_for_snapshot(&engine, Duration::from_secs(5), |s| {
            !s.is_playing && s.is_loading
        })
        .expect("waits for the connection");
        assert_eq!(waiting.track_id, "dead_1");
        assert!(waiting.position_sec > 1.0);
        thread::sleep(Duration::from_secs(2));
        assert_eq!(engine.snapshot().track_id, "dead_1");
        engine.toggle_pause();
        let stopped = wait_for_snapshot(&engine, Duration::from_secs(2), |s| !s.is_loading)
            .expect("pausing gives up waiting");
        assert!(!stopped.is_playing);
        assert_eq!(stopped.track_id, "dead_1");

        engine.stop();
        let _ = std::fs::remove_dir_all(&dir);
    }

    fn wav_track(dir: &std::path::Path, id: &str, secs: u32) -> TrackItem {
        let path = dir.join(format!("{id}.wav"));
        write_test_wav(&path, secs);
        TrackItem {
            id: id.to_string(),
            title: id.to_string(),
            artist: "Tester".to_string(),
            album: "Test".to_string(),
            duration_secs: u64::from(secs),
            path_or_url: path.to_string_lossy().to_string(),
            cover_art: None,
            source: TrackSource::Local,
            file_size_bytes: None,
        }
    }

    fn upcoming_index(engine: &AudioEngine) -> Option<usize> {
        engine.queue_state.lock().unwrap().upcoming.as_ref().map(|(index, _)| *index)
    }

    #[test]
    fn crossfade_follows_queue_changes_made_after_the_next_track_was_opened() {
        let dir = std::env::temp_dir().join(format!("ferrum_requeue_test_{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let tracks = ["loc_q1", "loc_q2", "loc_q3"].map(|id| wav_track(&dir, id, 5)).to_vec();
        let engine = AudioEngine::new();
        engine.set_crossfade_secs(1);
        engine.set_queue_and_play(tracks, 0).expect("play");
        thread::sleep(Duration::from_millis(600));
        engine.move_queue_item(2, 1);

        let next = wait_for_snapshot(&engine, Duration::from_secs(8), |s| {
            s.is_playing && s.track_id != "loc_q1"
        })
        .expect("move on");
        assert_eq!((next.track_id.as_str(), next.queue_index), ("loc_q3", 1));
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn next_button_plays_the_shuffled_track_that_was_opened_ahead() {
        let dir = std::env::temp_dir().join(format!("ferrum_shuffle_test_{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let tracks: Vec<_> = (0..6).map(|i| wav_track(&dir, &format!("loc_s{i}"), 3)).collect();
        let engine = AudioEngine::new();
        engine.toggle_shuffle();
        engine.set_queue_and_play(tracks, 0).expect("play");
        for _ in 0..3 {
            wait_for_snapshot(&engine, Duration::from_secs(2), |_| upcoming_index(&engine).is_some())
                .expect("open the next track ahead");
            let expected = upcoming_index(&engine).unwrap() as u32;
            assert_eq!(engine.next_track().expect("next").queue_index, expected);
        }
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn end_of_track_sleep_stops_instead_of_advancing() {
        use crate::playback_tracker::SleepModeDto;
        let dir = std::env::temp_dir().join(format!("ferrum_sleep_test_{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let tracks: Vec<TrackItem> = ["loc_sleep_1", "loc_sleep_2"]
            .iter()
            .map(|id| {
                let path = dir.join(format!("{id}.wav"));
                write_test_wav(&path, 4);
                TrackItem {
                    id: id.to_string(),
                    title: id.to_string(),
                    artist: "Tester".to_string(),
                    album: "Test".to_string(),
                    duration_secs: 4,
                    path_or_url: path.to_string_lossy().to_string(),
                    cover_art: None,
                    source: TrackSource::Local,
                    file_size_bytes: None,
                }
            })
            .collect();

        let engine = AudioEngine::new();
        let events = Arc::new(Mutex::new(Vec::new()));
        let seen = Arc::clone(&events);
        engine.tracker().listen(move |event| {
            seen.lock().unwrap().push(event);
            true
        });
        engine.tracker().set_visible(false);
        // Chuyển bài mượt cũng không được sang bài kế.
        engine.set_crossfade_secs(1);
        engine.tracker().set_sleep(SleepModeDto::EndOfTrack, 0);
        engine.set_queue_and_play(tracks, 0).expect("play first");

        wait_for_snapshot(&engine, Duration::from_secs(8), |s| !s.has_track)
            .expect("stop at the end of the first track");
        thread::sleep(Duration::from_millis(300));

        let events = events.lock().unwrap();
        assert_eq!(events.iter().filter(|e| e.sleep_fired).count(), 1);
        assert!(events.iter().all(|e| e.snapshot.track_id != "loc_sleep_2"));
        let played: Vec<_> = events
            .iter()
            .filter_map(|e| e.played_track.as_ref().map(|t| t.id.as_str()))
            .collect();
        assert_eq!(played, ["loc_sleep_1"]);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn crossfade_starts_next_track_before_current_track_ends() {
        let dir = std::env::temp_dir().join(format!("ferrum_crossfade_test_{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let wav1 = dir.join("track1.wav");
        let wav2 = dir.join("track2.wav");
        write_test_wav(&wav1, 3);
        write_test_wav(&wav2, 3);

        let make_track = |id: &str, path: &std::path::Path| TrackItem {
            id: id.to_string(),
            title: id.to_string(),
            artist: "Tester".to_string(),
            album: "Test".to_string(),
            duration_secs: 3,
            path_or_url: path.to_string_lossy().to_string(),
            cover_art: None,
            source: TrackSource::Local,
            file_size_bytes: None,
        };
        let tracks = vec![
            make_track("loc_cf_1", &wav1),
            make_track("loc_cf_2", &wav2),
        ];

        let engine = AudioEngine::new();
        engine.set_crossfade_secs(1);
        let started = Instant::now();
        engine.set_queue_and_play(tracks, 0).expect("play first");

        let switched = wait_for_snapshot(&engine, Duration::from_secs(6), |s| {
            s.track_id == "loc_cf_2" && s.is_playing
        })
        .expect("crossfade switches to second track");
        assert_eq!(switched.queue_index, 1);
        assert!(
            started.elapsed() < Duration::from_millis(2800),
            "crossfade should switch before the 3s track finishes, took {:?}",
            started.elapsed()
        );

        engine.stop();
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn speed_changes_how_fast_the_song_plays_and_seeks_stay_exact() {
        let dir = std::env::temp_dir().join(format!("ferrum_speed_test_{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let tracks = vec![wav_track(&dir, "loc_speed_1", 12), wav_track(&dir, "loc_speed_2", 4)];

        let engine = AudioEngine::new();
        assert_eq!(engine.set_speed(1.5).speed, 1.5);
        engine.set_queue_and_play(tracks, 0).expect("play");
        let position = || engine.snapshot().position_sec;

        let from = position();
        thread::sleep(Duration::from_secs(1));
        let fast = position() - from;
        assert!((1.3..1.7).contains(&fast), "{fast}");

        // Đổi tốc độ giữa bài không làm nhảy vị trí.
        let before = position();
        engine.set_speed(0.75);
        thread::sleep(Duration::from_secs(1));
        let slow = position() - before;
        assert!((0.6..0.95).contains(&slow), "{slow}");

        // Tua tới giây 9 ở tốc độ 1.5: ba giây cuối nghe trong hai giây, nên bài
        // kế phải bắt đầu đúng lúc đó nếu nhạc và đồng hồ khớp nhau.
        engine.set_speed(1.5);
        thread::sleep(Duration::from_millis(100));
        engine.seek(9);
        let started = Instant::now();
        wait_for_snapshot(&engine, Duration::from_secs(5), |s| {
            s.track_id == "loc_speed_2" && s.is_playing
        })
        .expect("next song");
        let took = started.elapsed().as_secs_f64();
        assert!((1.7..2.6).contains(&took), "{took}");

        engine.stop();
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn play_pause_switch_and_stop_updates_snapshot_immediately() {
        let dir = std::env::temp_dir().join(format!("ferrum_audio_test_{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let wav1 = dir.join("track1.wav");
        let wav2 = dir.join("track2.wav");
        write_test_wav(&wav1, 2);
        write_test_wav(&wav2, 2);

        let tracks = vec![
            TrackItem {
                id: "loc_1".to_string(),
                title: "Track 1".to_string(),
                artist: "Tester".to_string(),
                album: "Test".to_string(),
                duration_secs: 2,
                path_or_url: wav1.to_string_lossy().to_string(),
                cover_art: None,
                source: TrackSource::Local,
                file_size_bytes: None,
            },
            TrackItem {
                id: "loc_2".to_string(),
                title: "Track 2".to_string(),
                artist: "Tester".to_string(),
                album: "Test".to_string(),
                duration_secs: 2,
                path_or_url: wav2.to_string_lossy().to_string(),
                cover_art: None,
                source: TrackSource::Local,
                file_size_bytes: None,
            },
        ];

        let engine = AudioEngine::new();
        let snap1 = engine
            .set_queue_and_play(tracks, 0)
            .expect("play local wav1");
        assert!(snap1.has_track);
        assert!(snap1.is_playing);
        assert_eq!(snap1.track_id, "loc_1");

        let paused = engine.toggle_pause();
        assert!(paused.has_track);
        assert!(!paused.is_playing);

        let snap2 = engine.next_track().expect("switch while paused");
        assert!(snap2.has_track);
        assert!(snap2.is_playing);
        assert_eq!(snap2.track_id, "loc_2");

        let stopped = engine.stop();
        assert!(!stopped.has_track);
        assert!(!stopped.is_playing);

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn failed_track_stays_current_with_error_and_next_click_wins() {
        let dir = std::env::temp_dir().join(format!("ferrum_audio_fail_{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let wav = dir.join("ok.wav");
        write_test_wav(&wav, 2);
        let track = |id: &str, path: String| TrackItem {
            id: id.to_string(),
            title: id.to_string(),
            artist: "Tester".to_string(),
            album: "Test".to_string(),
            duration_secs: 2,
            path_or_url: path,
            cover_art: None,
            source: TrackSource::Local,
            file_size_bytes: None,
        };
        let good = track("ok", wav.to_string_lossy().to_string());
        let bad = track("bad", dir.join("missing.wav").to_string_lossy().to_string());

        let engine = AudioEngine::new();
        engine.set_queue_and_play(vec![good.clone()], 0).expect("play good");
        assert!(engine.set_queue_and_play(vec![bad], 0).is_err());
        let failed = engine.snapshot();
        assert_eq!(failed.track_id, "bad");
        assert!(!failed.is_playing && !failed.is_loading);
        assert!(failed.last_error.is_some());

        let recovered = engine.set_queue_and_play(vec![good], 0).expect("play again");
        assert_eq!(recovered.track_id, "ok");
        assert!(recovered.is_playing && recovered.last_error.is_none());
        engine.stop();
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn symphonia_local_wav_decodes_samples_and_duration() {
        let dir = std::env::temp_dir().join(format!("spytify_local_sym_{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(&dir).unwrap();
        let wav_path = dir.join("sample.wav");
        let sample_rate: u32 = 44100;
        let num_samples: u32 = 44100; // 1 second mono 16-bit PCM
        let data_size = num_samples * 2;
        let mut bytes = Vec::with_capacity(44 + data_size as usize);
        bytes.extend_from_slice(b"RIFF");
        bytes.extend_from_slice(&(36 + data_size).to_le_bytes());
        bytes.extend_from_slice(b"WAVE");
        bytes.extend_from_slice(b"fmt ");
        bytes.extend_from_slice(&16u32.to_le_bytes());
        bytes.extend_from_slice(&1u16.to_le_bytes());
        bytes.extend_from_slice(&1u16.to_le_bytes());
        bytes.extend_from_slice(&sample_rate.to_le_bytes());
        bytes.extend_from_slice(&(sample_rate * 2).to_le_bytes());
        bytes.extend_from_slice(&2u16.to_le_bytes());
        bytes.extend_from_slice(&16u16.to_le_bytes());
        bytes.extend_from_slice(b"data");
        bytes.extend_from_slice(&data_size.to_le_bytes());
        for i in 0..num_samples {
            let t = i as f32 / sample_rate as f32;
            let s = ((t * 440.0 * std::f32::consts::TAU).sin() * 8000.0) as i16;
            bytes.extend_from_slice(&s.to_le_bytes());
        }
        std::fs::write(&wav_path, &bytes).unwrap();

        let normalized = normalize_local_path(&format!("file:///{}", wav_path.to_string_lossy()));
        let file = File::open(&normalized).expect("open normalized wav");
        let source = SymphoniaStreamSource::new_from_media_source(Box::new(file), Some("wav"))
            .expect("decode local wav via symphonia");
        assert_eq!(source.channels(), 1);
        assert_eq!(source.sample_rate(), sample_rate);
        assert_eq!(source.total_duration().map(|d| d.as_secs()), Some(1));
        assert_eq!(source.take(512).count(), 512);

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    #[ignore]
    fn live_youtube_stream_fetches_and_decodes() {
        let track = TrackItem {
            id: "yt_dQw4w9WgXcQ".to_string(),
            title: "Never Gonna Give You Up".to_string(),
            artist: "Rick Astley".to_string(),
            album: "YouTube".to_string(),
            duration_secs: 213,
            path_or_url: "dQw4w9WgXcQ".to_string(),
            cover_art: None,
            source: TrackSource::YouTube,
            file_size_bytes: None,
        };
        let (reader, _dur) = AudioEngine::open_online_audio_stream(&track).expect("open yt stream");
        let source = SymphoniaStreamSource::new(reader, Some("m4a"))
            .expect("decode yt audio with symphonia");
        assert!(source.channels() > 0);
        assert!(source.sample_rate() > 0);
        assert_eq!(source.take(1024).count(), 1024);
    }

    #[test]
    #[ignore = "cần mạng"]
    fn live_soundcloud_song_plays_to_the_end_and_seeks() {
        let song = sources::soundcloud::search_soundcloud("DAVID Laid OUTSIDE SLOWED Lovell");
        let songs = tokio::runtime::Runtime::new().unwrap().block_on(song).unwrap();
        let song = songs.first().expect("song");
        println!("{} {}", song.title, song.url_or_id);
        let mut track = online(song.url_or_id.clone(), &song.title, song.duration_secs);
        track.source = TrackSource::SoundCloud;
        let started = Instant::now();
        let (reader, secs) = AudioEngine::open_online_audio_stream(&track).expect("stream");
        let mut source = SymphoniaStreamSource::new(reader, None).expect("open");
        println!("mở sau {:?}", started.elapsed());
        let per_sec = source.sample_rate() as f64 * source.channels() as f64;
        assert!((source.by_ref().count() as f64 / per_sec - secs as f64).abs() < 2.0);
        source.try_seek(Duration::from_secs(secs - 10)).expect("seek");
        assert!((source.count() as f64 / per_sec - 10.0).abs() < 2.0);
    }

    #[test]
    fn removing_playing_track_advances_or_stops_according_to_repeat_mode() {
        let dir = std::env::temp_dir().join(format!("ferrum_remove_playing_{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let make = |ids: &[&str]| ids.iter().map(|id| wav_track(&dir, id, 1)).collect::<Vec<_>>();

        // 1. Xóa bài đầu (repeat = all) -> hết bài A phát sang bài B.
        {
            let engine = AudioEngine::new();
            engine.set_queue_and_play(make(&["r_a", "r_b", "r_c"]), 0).unwrap();
            engine.remove_from_queue(0);
            let next = wait_for_snapshot(&engine, Duration::from_secs(5), |s| {
                s.is_playing && s.track_id == "r_b"
            })
            .expect("should advance to second track after removing first");
            assert_eq!(next.queue_index, 0);
            engine.stop();
        }

        // 2. Xóa bài giữa (repeat = all) -> hết bài B phát sang bài C.
        {
            let engine = AudioEngine::new();
            engine.set_queue_and_play(make(&["r_a", "r_b", "r_c"]), 1).unwrap();
            engine.remove_from_queue(1);
            let next = wait_for_snapshot(&engine, Duration::from_secs(5), |s| {
                s.is_playing && s.track_id == "r_c"
            })
            .expect("should advance to third track after removing middle");
            assert_eq!(next.queue_index, 1);
            engine.stop();
        }

        // 3. Xóa bài cuối khi repeat = all -> hết bài C quay về bài đầu A.
        {
            let engine = AudioEngine::new();
            engine.set_queue_and_play(make(&["r_a", "r_b", "r_c"]), 2).unwrap();
            engine.remove_from_queue(2);
            let next = wait_for_snapshot(&engine, Duration::from_secs(5), |s| {
                s.is_playing && s.track_id == "r_a"
            })
            .expect("should wrap to first track after removing last in repeat=all");
            assert_eq!(next.queue_index, 0);
            engine.stop();
        }

        // 4. Xóa bài cuối khi repeat = off -> hết bài C thì dừng.
        {
            let engine = AudioEngine::new();
            // all -> one -> off
            engine.cycle_repeat_mode();
            engine.cycle_repeat_mode();
            assert_eq!(engine.snapshot().repeat_mode, "off");
            engine.set_queue_and_play(make(&["r_a", "r_b", "r_c"]), 2).unwrap();
            engine.remove_from_queue(2);
            let stopped = wait_for_snapshot(&engine, Duration::from_secs(5), |s| !s.is_playing)
                .expect("should stop after removing last in repeat=off");
            assert_eq!(stopped.track_id, "r_c");
            thread::sleep(Duration::from_millis(300));
            assert!(!engine.snapshot().is_playing);
            engine.stop();
        }

        // 5. Xóa bài duy nhất -> hết bài thì dừng.
        {
            let engine = AudioEngine::new();
            engine.set_queue_and_play(make(&["r_only"]), 0).unwrap();
            engine.remove_from_queue(0);
            wait_for_snapshot(&engine, Duration::from_secs(5), |s| !s.is_playing)
                .expect("should stop after removing the only track");
            thread::sleep(Duration::from_millis(300));
            assert!(!engine.snapshot().is_playing);
            engine.stop();
        }

        // 6. Lặp một bài (repeat = one) mà xóa bài đang phát -> sang bài kế.
        {
            let engine = AudioEngine::new();
            // all -> one
            engine.cycle_repeat_mode();
            assert_eq!(engine.snapshot().repeat_mode, "one");
            engine.set_queue_and_play(make(&["r_a", "r_b"]), 0).unwrap();
            engine.remove_from_queue(0);
            let next = wait_for_snapshot(&engine, Duration::from_secs(5), |s| {
                s.is_playing && s.track_id == "r_b"
            })
            .expect("should advance to next track after removing playing track in repeat=one");
            assert_eq!(next.queue_index, 0);
            engine.stop();
        }

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn shuffle_next_track_never_repeats_current_for_2_3_and_6_tracks() {
        let dir = std::env::temp_dir().join(format!("ferrum_shuffle_next_{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();

        for count in [2usize, 3, 6] {
            let tracks: Vec<_> = (0..count)
                .map(|i| wav_track(&dir, &format!("shuf_{count}_{i}"), 60))
                .collect();
            let engine = AudioEngine::new();
            engine.toggle_shuffle();
            // Kể cả khi repeat = one, bấm Bài tiếp vẫn phải sang bài khác.
            engine.cycle_repeat_mode();
            assert_eq!(engine.snapshot().repeat_mode, "one");

            engine.set_queue_and_play(tracks, 0).unwrap();
            let mut prev = engine.snapshot().track_id;
            let mut seen = std::collections::HashSet::new();
            seen.insert(prev.clone());

            for _ in 0..8 {
                let snap = engine.next_track().expect("next_track");
                assert_ne!(
                    snap.track_id, prev,
                    "shuffle next_track repeated {prev} for queue len {count}"
                );
                prev = snap.track_id;
                seen.insert(prev.clone());
            }
            if count == 6 {
                assert!(
                    seen.len() >= 3,
                    "queue of 6 should visit more than 2 tracks, got {:?}",
                    seen
                );
            }
            engine.stop();
        }

        let _ = std::fs::remove_dir_all(&dir);
    }
}
