use crate::models::{PlaybackStatus, Track, TrackSource};
use rodio::source::SeekError;
use rodio::{Decoder, OutputStream, Sink, Source};
use std::f32::consts::PI;
use std::fs::File;
use std::io::{BufReader, Cursor};
use std::sync::mpsc::{channel, Receiver, Sender};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

const EQ_CENTER_FREQS_HZ: [f32; 10] = [
    32.0, 64.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0,
];
const EQ_PEAK_Q: f32 = 1.2;
const SPECTRUM_N: usize = 256;

#[derive(Debug, Clone)]
pub struct EqDspParams {
    pub enabled: bool,
    pub gains: [f32; 10],
    pub vocal_cut: bool,
    pub version: u64,
}

impl Default for EqDspParams {
    fn default() -> Self {
        Self {
            enabled: true,
            gains: [0.0; 10],
            vocal_cut: false,
            version: 0,
        }
    }
}

/// RBJ Audio EQ Cookbook Peaking EQ biquad (Direct Form II Transposed, stereo state).
#[derive(Debug, Clone)]
pub struct PeakingBiquad {
    b0: f32,
    b1: f32,
    b2: f32,
    a1: f32,
    a2: f32,
    bypass: bool,
    z1: [f32; 2],
    z2: [f32; 2],
}

impl PeakingBiquad {
    pub fn identity() -> Self {
        Self {
            b0: 1.0,
            b1: 0.0,
            b2: 0.0,
            a1: 0.0,
            a2: 0.0,
            bypass: true,
            z1: [0.0; 2],
            z2: [0.0; 2],
        }
    }

    pub fn from_params(sample_rate: f32, freq_hz: f32, q: f32, gain_db: f32) -> Self {
        if gain_db.abs() < 0.05
            || sample_rate <= 0.0
            || freq_hz <= 0.0
            || freq_hz >= sample_rate * 0.45
        {
            return Self::identity();
        }
        let a = 10.0_f32.powf(gain_db / 40.0);
        let w0 = 2.0 * PI * freq_hz / sample_rate;
        let cos_w0 = w0.cos();
        let alpha = w0.sin() / (2.0 * q.max(0.1));

        let b0 = 1.0 + alpha * a;
        let b1 = -2.0 * cos_w0;
        let b2 = 1.0 - alpha * a;
        let a0 = 1.0 + alpha / a;
        let a1 = -2.0 * cos_w0;
        let a2 = 1.0 - alpha / a;

        Self {
            b0: b0 / a0,
            b1: b1 / a0,
            b2: b2 / a0,
            a1: a1 / a0,
            a2: a2 / a0,
            bypass: false,
            z1: [0.0; 2],
            z2: [0.0; 2],
        }
    }

    #[inline]
    pub fn reset_state(&mut self) {
        self.z1 = [0.0; 2];
        self.z2 = [0.0; 2];
    }

    #[inline]
    pub fn process_sample(&mut self, ch_idx: usize, x: f32) -> f32 {
        if self.bypass {
            return x;
        }
        let c = ch_idx.min(1);
        let y = self.b0 * x + self.z1[c];
        self.z1[c] = self.b1 * x - self.a1 * y + self.z2[c];
        self.z2[c] = self.b2 * x - self.a2 * y;
        y
    }
}

/// Computes 24 log-spaced magnitude bins (45 Hz..14,000 Hz) over a 256-sample mono window using Hann-windowed Goertzel filters.
pub fn compute_spectrum_24_goertzel(samples: &[f32], sample_rate: f32) -> [f32; 24] {
    let mut out = [0.0f32; 24];
    let n = samples.len().min(SPECTRUM_N);
    if n < 16 || sample_rate <= 0.0 {
        return out;
    }

    let min_f = 45.0_f32;
    let max_f = 14000.0_f32.min(sample_rate * 0.45);
    if max_f <= min_f {
        return out;
    }
    let ratio = max_f / min_f;

    let mut windowed = [0.0f32; SPECTRUM_N];
    let denom = (n - 1).max(1) as f32;
    for i in 0..n {
        let w = 0.5 * (1.0 - (2.0 * PI * (i as f32) / denom).cos());
        windowed[i] = samples[i] * w;
    }

    for (band_idx, bin) in out.iter_mut().enumerate() {
        let t = (band_idx as f32) / 23.0;
        let freq = min_f * ratio.powf(t);
        let k = (0.5 + (n as f32) * freq / sample_rate).round().max(1.0);
        let omega = (2.0 * PI * k) / (n as f32);
        let coeff = 2.0 * omega.cos();

        let mut q1 = 0.0_f32;
        let mut q2 = 0.0_f32;
        for &s in &windowed[..n] {
            let q0 = coeff * q1 - q2 + s;
            q2 = q1;
            q1 = q0;
        }
        let power = (q1 * q1 + q2 * q2 - q1 * q2 * coeff).max(0.0);
        let mag = power.sqrt() / (n as f32 * 0.5);
        *bin = ((20.0 * (mag + 1e-6).log10() + 54.0) / 48.0).clamp(0.0, 1.0);
    }

    out
}

pub struct EqSpectrumSource<S> {
    inner: S,
    channels: usize,
    sample_rate: f32,
    eq_shared: Arc<Mutex<EqDspParams>>,
    spectrum_shared: Arc<Mutex<[f32; 24]>>,
    cached_version: u64,
    params: EqDspParams,
    filters: Vec<PeakingBiquad>,
    ch_cursor: usize,
    poll_countdown: usize,
    pending_mono: f32,
    ring: [f32; SPECTRUM_N],
    ring_pos: usize,
    frames_since_fft: usize,
    smooth_bins: [f32; 24],
    stereo_left_buf: Option<f32>,
    stereo_right_pending: Option<f32>,
}

impl<S> EqSpectrumSource<S>
where
    S: Source<Item = f32>,
{
    pub fn new(
        inner: S,
        eq_shared: Arc<Mutex<EqDspParams>>,
        spectrum_shared: Arc<Mutex<[f32; 24]>>,
    ) -> Self {
        let channels = inner.channels().max(1) as usize;
        let sample_rate = inner.sample_rate().max(8000) as f32;
        let params = eq_shared.lock().map(|g| g.clone()).unwrap_or_default();
        let filters = Self::build_filters(sample_rate, &params);
        let cached_version = params.version;

        Self {
            inner,
            channels,
            sample_rate,
            eq_shared,
            spectrum_shared,
            cached_version,
            params,
            filters,
            ch_cursor: 0,
            poll_countdown: 64,
            pending_mono: 0.0,
            ring: [0.0; SPECTRUM_N],
            ring_pos: 0,
            frames_since_fft: 0,
            smooth_bins: [0.0; 24],
            stereo_left_buf: None,
            stereo_right_pending: None,
        }
    }

    fn build_filters(sample_rate: f32, params: &EqDspParams) -> Vec<PeakingBiquad> {
        EQ_CENTER_FREQS_HZ
            .iter()
            .enumerate()
            .map(|(idx, &freq)| {
                let mut g = if params.enabled { params.gains[idx] } else { 0.0 };
                if params.vocal_cut && (4..=6).contains(&idx) {
                    g = (g - 14.0).clamp(-15.0, 15.0);
                }
                PeakingBiquad::from_params(sample_rate, freq, EQ_PEAK_Q, g)
            })
            .collect()
    }

    fn maybe_refresh_eq(&mut self) {
        if self.poll_countdown > 0 {
            self.poll_countdown -= 1;
            return;
        }
        self.poll_countdown = 64;
        if let Ok(guard) = self.eq_shared.try_lock() {
            if guard.version != self.cached_version {
                self.params = guard.clone();
                self.cached_version = guard.version;
                let prev_states: Vec<([f32; 2], [f32; 2])> =
                    self.filters.iter().map(|f| (f.z1, f.z2)).collect();
                self.filters = Self::build_filters(self.sample_rate, &self.params);
                for (f, (z1, z2)) in self.filters.iter_mut().zip(prev_states) {
                    if !f.bypass {
                        f.z1 = z1;
                        f.z2 = z2;
                    }
                }
            }
        }
    }

    #[inline]
    fn process_eq_sample(&mut self, ch: usize, raw: f32) -> f32 {
        let mut s = raw;
        if self.params.enabled || self.params.vocal_cut {
            for f in &mut self.filters {
                s = f.process_sample(ch, s);
            }
        }
        let clamped = s.clamp(-1.0, 1.0);
        self.push_spectrum_sample(ch, clamped);
        clamped
    }

    fn push_spectrum_sample(&mut self, ch: usize, sample: f32) {
        self.pending_mono += sample;
        if ch + 1 < self.channels {
            return;
        }
        let mono = self.pending_mono / (self.channels as f32);
        self.pending_mono = 0.0;
        self.ring[self.ring_pos] = mono;
        self.ring_pos = (self.ring_pos + 1) % SPECTRUM_N;
        self.frames_since_fft += 1;

        if self.frames_since_fft >= 512 {
            self.frames_since_fft = 0;
            let mut linear = [0.0f32; SPECTRUM_N];
            let tail = SPECTRUM_N - self.ring_pos;
            linear[..tail].copy_from_slice(&self.ring[self.ring_pos..]);
            linear[tail..].copy_from_slice(&self.ring[..self.ring_pos]);

            let raw_bins = compute_spectrum_24_goertzel(&linear, self.sample_rate);
            for (s, &r) in self.smooth_bins.iter_mut().zip(raw_bins.iter()) {
                let k = if r > *s { 0.55 } else { 0.25 };
                *s = (*s + (r - *s) * k).clamp(0.0, 1.0);
            }
            if let Ok(mut out) = self.spectrum_shared.try_lock() {
                *out = self.smooth_bins;
            }
        }
    }
}

impl<S> Iterator for EqSpectrumSource<S>
where
    S: Source<Item = f32>,
{
    type Item = f32;

    fn next(&mut self) -> Option<f32> {
        if let Some(right_sample) = self.stereo_right_pending.take() {
            let out = self.process_eq_sample(1, right_sample);
            self.ch_cursor = 0;
            return Some(out);
        }

        self.maybe_refresh_eq();

        if self.params.vocal_cut && self.channels == 2 && self.ch_cursor == 0 {
            let left = self.inner.next()?;
            let Some(right) = self.inner.next() else {
                let out = self.process_eq_sample(0, left);
                return Some(out);
            };
            let mid = 0.5 * (left + right);
            let side = 0.5 * (left - right);
            let cancelled_l = side + 0.22 * mid;
            let cancelled_r = -side + 0.22 * mid;
            let out_l = self.process_eq_sample(0, cancelled_l);
            self.stereo_right_pending = Some(cancelled_r);
            self.ch_cursor = 1;
            return Some(out_l);
        }

        let sample = match self.stereo_left_buf.take() {
            Some(s) => s,
            None => self.inner.next()?,
        };
        let ch = self.ch_cursor;
        self.ch_cursor = (self.ch_cursor + 1) % self.channels;
        Some(self.process_eq_sample(ch, sample))
    }
}

impl<S> Source for EqSpectrumSource<S>
where
    S: Source<Item = f32>,
{
    fn current_frame_len(&self) -> Option<usize> {
        self.inner.current_frame_len()
    }

    fn channels(&self) -> u16 {
        self.inner.channels()
    }

    fn sample_rate(&self) -> u32 {
        self.inner.sample_rate()
    }

    fn total_duration(&self) -> Option<Duration> {
        self.inner.total_duration()
    }

    fn try_seek(&mut self, pos: Duration) -> Result<(), SeekError> {
        self.stereo_left_buf = None;
        self.stereo_right_pending = None;
        self.ch_cursor = 0;
        self.pending_mono = 0.0;
        for f in &mut self.filters {
            f.reset_state();
        }
        self.inner.try_seek(pos)
    }
}

#[derive(Debug, Clone)]
pub enum AudioCommand {
    Play(Track),
    Pause,
    Resume,
    Stop,
    SetVolume(f32),
    Seek(u64),
}

#[derive(Clone)]
pub struct AudioPlayerManager {
    sender: Arc<Mutex<Sender<AudioCommand>>>,
    status: Arc<Mutex<PlaybackStatus>>,
    eq_params: Arc<Mutex<EqDspParams>>,
    spectrum_24: Arc<Mutex<[f32; 24]>>,
}

impl AudioPlayerManager {
    pub fn new() -> Self {
        let (tx, rx) = channel::<AudioCommand>();
        let status = Arc::new(Mutex::new(PlaybackStatus {
            is_playing: false,
            current_time_secs: 0.0,
            duration_secs: 0,
            volume: 0.8,
            current_track: None,
        }));
        let eq_params = Arc::new(Mutex::new(EqDspParams::default()));
        let spectrum_24 = Arc::new(Mutex::new([0.0f32; 24]));

        Self::spawn_audio_thread(
            rx,
            Arc::clone(&status),
            Arc::clone(&eq_params),
            Arc::clone(&spectrum_24),
        );

        Self {
            sender: Arc::new(Mutex::new(tx)),
            status,
            eq_params,
            spectrum_24,
        }
    }

    pub fn set_eq(&self, enabled: bool, gains: [f32; 10], vocal_cut: bool) {
        if let Ok(mut guard) = self.eq_params.lock() {
            guard.enabled = enabled;
            for (dst, &src) in guard.gains.iter_mut().zip(gains.iter()) {
                *dst = src.clamp(-15.0, 15.0);
            }
            guard.vocal_cut = vocal_cut;
            guard.version = guard.version.wrapping_add(1);
        }
    }

    pub fn get_spectrum_24(&self) -> [f32; 24] {
        self.spectrum_24.lock().map(|b| *b).unwrap_or([0.0; 24])
    }

    fn fetch_online_audio_bytes(track: &Track) -> Result<(Vec<u8>, u64), String> {
        let rt = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .map_err(|e| e.to_string())?;

        rt.block_on(async {
            let (stream_url, resolved_dur) = match track.source {
                TrackSource::YouTube => {
                    let resolved = crate::sources::youtube::resolve_youtube_music_stream(
                        &track.path_or_url,
                        &track.title,
                        &track.artist,
                    )
                    .await?;
                    let url = resolved.stream_url.ok_or_else(|| {
                        "Không lấy được luồng audio trực tiếp từ YouTube Music".to_string()
                    })?;
                    let dur = if resolved.duration_secs > 0 {
                        resolved.duration_secs
                    } else {
                        track.duration_secs
                    };
                    (url, dur)
                }
                TrackSource::Audius | TrackSource::SoundCloud => {
                    let url = if track.source == TrackSource::Audius
                        && !track.path_or_url.starts_with("http")
                    {
                        format!(
                            "https://api.audius.co/v1/tracks/{}/stream?app_name=Spytify",
                            track.path_or_url
                        )
                    } else {
                        track.path_or_url.clone()
                    };
                    (url, track.duration_secs)
                }
                TrackSource::Local => {
                    return Err("Local track uses direct file reader".to_string());
                }
            };

            let client = reqwest::Client::builder()
                .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36")
                .redirect(reqwest::redirect::Policy::limited(10))
                .timeout(Duration::from_secs(20))
                .build()
                .map_err(|e| e.to_string())?;

            let res = client
                .get(&stream_url)
                .send()
                .await
                .map_err(|e| e.to_string())?;

            if !res.status().is_success() {
                return Err(format!("HTTP stream status: {}", res.status()));
            }

            let bytes = res.bytes().await.map_err(|e| e.to_string())?;
            Ok((bytes.to_vec(), resolved_dur))
        })
    }

    fn spawn_audio_thread(
        rx: Receiver<AudioCommand>,
        thread_status: Arc<Mutex<PlaybackStatus>>,
        eq_params: Arc<Mutex<EqDspParams>>,
        spectrum_24: Arc<Mutex<[f32; 24]>>,
    ) {
        thread::spawn(move || {
            let mut _stream: Option<OutputStream> = None;
            let mut sink: Option<Sink> = None;
            let mut current_track: Option<Track> = None;
            let mut volume: f32 = 0.8;
            let mut is_paused = false;
            let mut start_time: Option<Instant> = None;
            let mut elapsed_before_pause: u64 = 0;

            let init_output =
                |sink_opt: &mut Option<Sink>, stream_opt: &mut Option<OutputStream>, vol: f32| {
                    match OutputStream::try_default() {
                        Ok((s, handle)) => {
                            *stream_opt = Some(s);
                            *sink_opt = Sink::try_new(&handle).ok();
                            if let Some(snk) = sink_opt.as_ref() {
                                snk.set_volume(vol);
                            }
                        }
                        Err(e) => {
                            eprintln!("[Spytify Audio] Output device init error: {}", e);
                        }
                    }
                };

            init_output(&mut sink, &mut _stream, volume);

            loop {
                let loop_step = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                    match rx.recv_timeout(Duration::from_millis(250)) {
                        Ok(AudioCommand::Play(mut track)) => {
                            if sink.is_none() {
                                init_output(&mut sink, &mut _stream, volume);
                            }
                            if let Some(s) = &sink {
                                s.stop();
                            }

                            if track.source == TrackSource::Local {
                                let file_path = &track.path_or_url;
                                if let Ok(file) = File::open(file_path) {
                                    let reader = BufReader::new(file);
                                    let decode_res =
                                        std::panic::catch_unwind(std::panic::AssertUnwindSafe(
                                            || Decoder::new(reader),
                                        ));
                                    if let Ok(Ok(source)) = decode_res {
                                        let wrapped = EqSpectrumSource::new(
                                            source.convert_samples::<f32>(),
                                            Arc::clone(&eq_params),
                                            Arc::clone(&spectrum_24),
                                        );
                                        if let Some(s) = &sink {
                                            let append_res = std::panic::catch_unwind(
                                                std::panic::AssertUnwindSafe(|| {
                                                    s.append(wrapped);
                                                    s.play();
                                                }),
                                            );
                                            if append_res.is_ok() {
                                                is_paused = false;
                                                start_time = Some(Instant::now());
                                                elapsed_before_pause = 0;
                                                current_track = Some(track);
                                            }
                                        }
                                    }
                                }
                            } else {
                                match Self::fetch_online_audio_bytes(&track) {
                                    Ok((bytes, resolved_dur)) => {
                                        if resolved_dur > 0 {
                                            track.duration_secs = resolved_dur;
                                        }
                                        let cursor = Cursor::new(bytes);
                                        let decode_res = std::panic::catch_unwind(
                                            std::panic::AssertUnwindSafe(|| Decoder::new(cursor)),
                                        );
                                        if let Ok(Ok(source)) = decode_res {
                                            let wrapped = EqSpectrumSource::new(
                                                source.convert_samples::<f32>(),
                                                Arc::clone(&eq_params),
                                                Arc::clone(&spectrum_24),
                                            );
                                            if let Some(s) = &sink {
                                                let append_res = std::panic::catch_unwind(
                                                    std::panic::AssertUnwindSafe(|| {
                                                        s.append(wrapped);
                                                        s.play();
                                                    }),
                                                );
                                                if append_res.is_ok() {
                                                    is_paused = false;
                                                    start_time = Some(Instant::now());
                                                    elapsed_before_pause = 0;
                                                    current_track = Some(track);
                                                }
                                            }
                                        }
                                    }
                                    Err(err) => {
                                        eprintln!(
                                            "[Spytify Native Stream] Failed to stream online track in Rust: {}",
                                            err
                                        );
                                    }
                                }
                            }
                        }
                        Ok(AudioCommand::Pause) => {
                            if let Some(s) = &sink {
                                if !is_paused {
                                    s.pause();
                                    is_paused = true;
                                    if let Some(start) = start_time {
                                        elapsed_before_pause += start.elapsed().as_secs();
                                        start_time = None;
                                    }
                                }
                            }
                            if let Ok(mut sp) = spectrum_24.lock() {
                                *sp = [0.0; 24];
                            }
                        }
                        Ok(AudioCommand::Resume) => {
                            if let Some(s) = &sink {
                                if is_paused {
                                    s.play();
                                    is_paused = false;
                                    start_time = Some(Instant::now());
                                }
                            }
                        }
                        Ok(AudioCommand::Stop) => {
                            if let Some(s) = &sink {
                                s.stop();
                            }
                            current_track = None;
                            is_paused = false;
                            start_time = None;
                            elapsed_before_pause = 0;
                            if let Ok(mut sp) = spectrum_24.lock() {
                                *sp = [0.0; 24];
                            }
                        }
                        Ok(AudioCommand::SetVolume(new_vol)) => {
                            let clamped = new_vol.clamp(0.0, 1.0);
                            volume = clamped;
                            if let Some(s) = &sink {
                                s.set_volume(clamped);
                            }
                        }
                        Ok(AudioCommand::Seek(position_secs)) => {
                            if let Some(s) = &sink {
                                let dur = Duration::from_secs(position_secs);
                                let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(
                                    || {
                                        let _ = s.try_seek(dur);
                                    },
                                ));
                                elapsed_before_pause = position_secs;
                                if !is_paused {
                                    start_time = Some(Instant::now());
                                }
                            }
                        }
                        Err(std::sync::mpsc::RecvTimeoutError::Timeout) => {}
                        Err(std::sync::mpsc::RecvTimeoutError::Disconnected) => {
                            return false;
                        }
                    }

                    let is_playing = sink
                        .as_ref()
                        .map(|s| !s.is_paused() && !s.empty())
                        .unwrap_or(false);
                    if !is_playing {
                        if let Ok(mut sp) = spectrum_24.lock() {
                            *sp = [0.0; 24];
                        }
                    }

                    let mut current_time_secs: f64 = elapsed_before_pause as f64;
                    if is_playing {
                        if let Some(start) = start_time {
                            current_time_secs += start.elapsed().as_secs_f64();
                        }
                    }

                    let duration = current_track.as_ref().map(|t| t.duration_secs).unwrap_or(0);

                    if let Ok(mut st) = thread_status.lock() {
                        st.is_playing = is_playing;
                        st.current_time_secs = current_time_secs.min(duration.max(1) as f64);
                        st.duration_secs = duration;
                        st.volume = volume;
                        st.current_track = current_track.clone();
                    }

                    true
                }));

                match loop_step {
                    Ok(should_continue) => {
                        if !should_continue {
                            break;
                        }
                    }
                    Err(panic_err) => {
                        eprintln!(
                            "[Spytify Audio] Caught panic in audio thread: {:?}",
                            panic_err
                        );
                        sink = None;
                        _stream = None;
                        init_output(&mut sink, &mut _stream, volume);
                    }
                }
            }
        });
    }

    fn send_command(&self, cmd: AudioCommand) -> Result<(), String> {
        let mut sender_guard = self.sender.lock().map_err(|e| e.to_string())?;
        if sender_guard.send(cmd.clone()).is_err() {
            let (new_tx, new_rx) = channel::<AudioCommand>();
            Self::spawn_audio_thread(
                new_rx,
                Arc::clone(&self.status),
                Arc::clone(&self.eq_params),
                Arc::clone(&self.spectrum_24),
            );
            *sender_guard = new_tx;
            sender_guard.send(cmd).map_err(|e| e.to_string())?;
        }
        Ok(())
    }

    pub fn play(&self, track: Track) -> Result<(), String> {
        self.send_command(AudioCommand::Play(track))
    }

    pub fn pause(&self) -> Result<(), String> {
        self.send_command(AudioCommand::Pause)
    }

    pub fn resume(&self) -> Result<(), String> {
        self.send_command(AudioCommand::Resume)
    }

    pub fn stop(&self) -> Result<(), String> {
        self.send_command(AudioCommand::Stop)
    }

    pub fn set_volume(&self, volume: f32) -> Result<(), String> {
        self.send_command(AudioCommand::SetVolume(volume))
    }

    pub fn seek(&self, position_secs: u64) -> Result<(), String> {
        self.send_command(AudioCommand::Seek(position_secs))
    }

    pub fn get_status(&self) -> PlaybackStatus {
        self.status
            .lock()
            .map(|st| st.clone())
            .unwrap_or(PlaybackStatus {
                is_playing: false,
                current_time_secs: 0.0,
                duration_secs: 0,
                volume: 0.8,
                current_track: None,
            })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn peaking_biquad_flat_gain_is_transparent() {
        let mut bq = PeakingBiquad::from_params(44100.0, 1000.0, 1.2, 0.0);
        assert!(bq.bypass);
        for i in 0..64 {
            let s = ((i as f32) * 0.25).sin() * 0.6;
            assert!((bq.process_sample(0, s) - s).abs() < 1e-6);
        }
    }

    #[test]
    fn peaking_biquad_boosts_target_frequency() {
        let sr = 44100.0_f32;
        let freq = 1000.0_f32;
        let mut boost = PeakingBiquad::from_params(sr, freq, 1.2, 12.0);
        let mut cut = PeakingBiquad::from_params(sr, freq, 1.2, -12.0);
        let mut in_rms = 0.0_f32;
        let mut boost_rms = 0.0_f32;
        let mut cut_rms = 0.0_f32;

        for n in 0..2048 {
            let x = 0.2 * (2.0 * PI * freq * (n as f32) / sr).sin();
            let yb = boost.process_sample(0, x);
            let yc = cut.process_sample(0, x);
            if n >= 512 {
                in_rms += x * x;
                boost_rms += yb * yb;
                cut_rms += yc * yc;
            }
        }
        assert!(boost_rms > in_rms * 3.0);
        assert!(cut_rms < in_rms * 0.3);
    }

    #[test]
    fn goertzel_spectrum_detects_sine_peak_in_expected_band() {
        let sr = 44100.0_f32;
        let mut buf = [0.0f32; SPECTRUM_N];
        for (i, slot) in buf.iter_mut().enumerate() {
            *slot = (2.0 * PI * 1000.0 * (i as f32) / sr).sin();
        }
        let bins = compute_spectrum_24_goertzel(&buf, sr);
        let (peak_idx, &peak_val) = bins
            .iter()
            .enumerate()
            .max_by(|a, b| a.1.total_cmp(b.1))
            .unwrap();
        // Band 12..14 covers ~750..1600 Hz on the 45..14000 Hz log grid.
        assert!((10..=15).contains(&peak_idx), "unexpected peak band {peak_idx}");
        assert!(peak_val > 0.7);
    }
}
