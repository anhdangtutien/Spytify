use rodio::source::SeekError;
use rodio::Source;
use std::f32::consts::PI;
use std::sync::{Arc, Mutex};
use std::time::Duration;

pub const EQ_CENTER_FREQS_HZ: [f32; 10] = [
    32.0, 64.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0,
];
const EQ_PEAK_Q: f32 = 1.2;
const SPECTRUM_N: usize = 256;

#[derive(Debug, Clone)]
pub struct EqDspParams {
    pub enabled: bool,
    pub gains: [f32; 10],
    pub vocal_cut: bool,
    /// Âm lượng vào trước EQ, chỉ có tác dụng khi EQ bật.
    pub preamp_db: f32,
    pub spatial_3d: bool,
    pub version: u64,
}

impl Default for EqDspParams {
    fn default() -> Self {
        Self {
            enabled: true,
            gains: [0.0; 10],
            vocal_cut: false,
            preamp_db: 0.0,
            spatial_3d: false,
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

/// Hệ số làm mượt để giá trị gần tới đích sau `ms` mili giây.
fn smoothing(sample_rate: f32, ms: f32) -> f32 {
    1.0 - (-1000.0 / (ms * sample_rate)).exp()
}

/// Mở rộng không gian của nhạc stereo.
///
/// Chỉ thay đổi phần khác nhau giữa hai tai: làm rộng phần đó và thêm hai tiếng
/// dội ngắn. Tổng hai kênh giữ nguyên nên giọng hát vẫn rõ và nghe loa mono
/// không mất tiếng. Âm trầm được để yên ở giữa.
struct Spatializer {
    delay: Vec<f32>,
    pos: usize,
    taps: [usize; 2],
    low: f32,
    low_coeff: f32,
    wet: f32,
    wet_coeff: f32,
}

impl Spatializer {
    const WIDTH: f32 = 0.7;
    const ECHO: [f32; 2] = [0.30, 0.20];

    fn new(sample_rate: f32, on: bool) -> Self {
        let taps = [0.013, 0.029].map(|secs: f32| (secs * sample_rate) as usize);
        Self {
            delay: vec![0.0; taps[1] + 1],
            pos: 0,
            taps,
            low: 0.0,
            low_coeff: 1.0 - (-2.0 * PI * 220.0 / sample_rate).exp(),
            wet: if on { 1.0 } else { 0.0 },
            wet_coeff: smoothing(sample_rate, 30.0),
        }
    }

    fn reset(&mut self) {
        self.delay.fill(0.0);
        self.low = 0.0;
    }

    #[inline]
    fn process(&mut self, on: bool, left: f32, right: f32) -> (f32, f32) {
        let mid = 0.5 * (left + right);
        let side = 0.5 * (left - right);
        let len = self.delay.len();
        self.delay[self.pos] = mid;
        let echo = |tap: usize| self.delay[(self.pos + len - tap) % len];
        let spread = side * Self::WIDTH
            + echo(self.taps[0]) * Self::ECHO[0]
            + echo(self.taps[1]) * Self::ECHO[1];
        self.pos = (self.pos + 1) % len;
        self.low += (spread - self.low) * self.low_coeff;

        let target = if on { 1.0 } else { 0.0 };
        self.wet += (target - self.wet) * self.wet_coeff;
        if (self.wet - target).abs() < 1e-4 {
            self.wet = target;
        }
        if self.wet == 0.0 {
            return (left, right);
        }
        let extra = (spread - self.low) * self.wet;
        (left + extra, right - extra)
    }
}

/// Hạ âm lượng ngay khi tiếng sắp vượt mức tối đa rồi thả dần, thay vì cắt cụt
/// đỉnh sóng gây rè. Tiếng chưa chạm mức tối đa thì đi qua nguyên vẹn.
struct Limiter {
    gain: f32,
    release: f32,
}

impl Limiter {
    fn new(sample_rate: f32) -> Self {
        Self {
            gain: 1.0,
            release: smoothing(sample_rate, 120.0),
        }
    }

    #[inline]
    fn gain_for(&mut self, peak: f32) -> f32 {
        self.gain += (1.0 - self.gain) * self.release;
        if self.gain > 0.9999 {
            self.gain = 1.0;
        }
        if peak * self.gain > 1.0 {
            self.gain = 1.0 / peak;
        }
        self.gain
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
    hann_window: [f32; SPECTRUM_N],
    goertzel_coeffs: [f32; 24],
    smooth_bins: [f32; 24],
    stereo_right_pending: Option<f32>,
    preamp: f32,
    preamp_coeff: f32,
    spatializer: Spatializer,
    limiter: Limiter,
}

fn precompute_hann() -> [f32; SPECTRUM_N] {
    let mut w = [0.0f32; SPECTRUM_N];
    let denom = (SPECTRUM_N - 1) as f32;
    for (i, slot) in w.iter_mut().enumerate() {
        *slot = 0.5 * (1.0 - (2.0 * PI * (i as f32) / denom).cos());
    }
    w
}

fn precompute_goertzel_coeffs(sample_rate: f32) -> [f32; 24] {
    let mut coeffs = [0.0f32; 24];
    let min_f = 45.0_f32;
    let max_f = 14000.0_f32.min(sample_rate * 0.45);
    if max_f <= min_f || sample_rate <= 0.0 {
        return coeffs;
    }
    let ratio = max_f / min_f;
    let n = SPECTRUM_N as f32;
    for (band_idx, slot) in coeffs.iter_mut().enumerate() {
        let t = (band_idx as f32) / 23.0;
        let freq = min_f * ratio.powf(t);
        let k = (0.5 + n * freq / sample_rate).round().max(1.0);
        let omega = (2.0 * PI * k) / n;
        *slot = 2.0 * omega.cos();
    }
    coeffs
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
        let spatial_3d = params.spatial_3d;
        let preamp = Self::target_preamp(&params);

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
            hann_window: precompute_hann(),
            goertzel_coeffs: precompute_goertzel_coeffs(sample_rate),
            smooth_bins: [0.0; 24],
            stereo_right_pending: None,
            preamp,
            preamp_coeff: smoothing(sample_rate, 15.0),
            spatializer: Spatializer::new(sample_rate, spatial_3d),
            limiter: Limiter::new(sample_rate),
        }
    }

    fn target_preamp(params: &EqDspParams) -> f32 {
        if params.enabled {
            10.0_f32.powf(params.preamp_db / 20.0)
        } else {
            1.0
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

    /// Nhích dần tới mức mới để kéo thanh Preamp không nghe tiếng lách tách.
    #[inline]
    fn step_preamp(&mut self) {
        let target = Self::target_preamp(&self.params);
        self.preamp += (target - self.preamp) * self.preamp_coeff;
        if (self.preamp - target).abs() < 1e-4 {
            self.preamp = target;
        }
    }

    #[inline]
    fn equalize(&mut self, ch: usize, raw: f32) -> f32 {
        let mut s = raw * self.preamp;
        if self.params.enabled || self.params.vocal_cut {
            for f in &mut self.filters {
                s = f.process_sample(ch, s);
            }
        }
        s
    }

    #[inline]
    fn finish(&mut self, ch: usize, sample: f32, gain: f32) -> f32 {
        let out = (sample * gain).clamp(-1.0, 1.0);
        self.push_spectrum_sample(ch, out);
        out
    }

    fn process_stereo(&mut self, mut left: f32, mut right: f32) -> (f32, f32) {
        if self.params.vocal_cut {
            let mid = 0.5 * (left + right);
            let side = 0.5 * (left - right);
            left = side + 0.22 * mid;
            right = -side + 0.22 * mid;
        }
        self.step_preamp();
        let left = self.equalize(0, left);
        let right = self.equalize(1, right);
        let (left, right) = self
            .spatializer
            .process(self.params.spatial_3d, left, right);
        let gain = self.limiter.gain_for(left.abs().max(right.abs()));
        (self.finish(0, left, gain), self.finish(1, right, gain))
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

        // Update visualizer at ~30 Hz (1536 frames @ 48 kHz) using precomputed
        // Hann & Goertzel tables to avoid trig/CPU spikes on mobile audio threads.
        if self.frames_since_fft >= 1536 {
            self.frames_since_fft = 0;
            let mut windowed = [0.0f32; SPECTRUM_N];
            let tail = SPECTRUM_N - self.ring_pos;
            for i in 0..tail {
                windowed[i] = self.ring[self.ring_pos + i] * self.hann_window[i];
            }
            for i in 0..self.ring_pos {
                windowed[tail + i] = self.ring[i] * self.hann_window[tail + i];
            }

            let half_n = SPECTRUM_N as f32 * 0.5;
            for (band_idx, s) in self.smooth_bins.iter_mut().enumerate() {
                let coeff = self.goertzel_coeffs[band_idx];
                let mut q1 = 0.0_f32;
                let mut q2 = 0.0_f32;
                for &sample in &windowed {
                    let q0 = coeff * q1 - q2 + sample;
                    q2 = q1;
                    q1 = q0;
                }
                let power = (q1 * q1 + q2 * q2 - q1 * q2 * coeff).max(0.0);
                let mag = power.sqrt() / half_n;
                let r = ((20.0 * (mag + 1e-6).log10() + 54.0) / 48.0).clamp(0.0, 1.0);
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
        if let Some(right) = self.stereo_right_pending.take() {
            return Some(right);
        }

        self.maybe_refresh_eq();

        let raw = self.inner.next()?;
        let sample = if raw.is_finite() { raw } else { 0.0 };
        if self.channels == 2 {
            let raw_r = self.inner.next().unwrap_or(0.0);
            let right = if raw_r.is_finite() { raw_r } else { 0.0 };
            let (left, right) = self.process_stereo(sample, right);
            self.stereo_right_pending = Some(right);
            return Some(left);
        }

        let ch = self.ch_cursor;
        self.ch_cursor = (self.ch_cursor + 1) % self.channels;
        if ch == 0 {
            self.step_preamp();
        }
        let sample = self.equalize(ch, sample);
        let gain = self.limiter.gain_for(sample.abs());
        Some(self.finish(ch, sample, gain))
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
        self.stereo_right_pending = None;
        self.ch_cursor = 0;
        self.pending_mono = 0.0;
        for f in &mut self.filters {
            f.reset_state();
        }
        self.spatializer.reset();
        self.inner.try_seek(pos)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use rodio::buffer::SamplesBuffer;

    /// Cho một giây nhạc stereo chạy qua bộ xử lý, trả về từng kênh.
    fn run(params: EqDspParams, wave: impl Fn(f32) -> (f32, f32)) -> (Vec<f32>, Vec<f32>) {
        let input: Vec<f32> = (0..44100)
            .flat_map(|n| {
                let (l, r) = wave(n as f32 / 44100.0);
                [l, r]
            })
            .collect();
        let out: Vec<f32> = EqSpectrumSource::new(
            SamplesBuffer::new(2, 44100, input),
            Arc::new(Mutex::new(params)),
            Arc::new(Mutex::new([0.0; 24])),
        )
        .collect();
        out.chunks(2).map(|frame| (frame[0], frame[1])).unzip()
    }

    fn tone(freq: f32, level: f32) -> impl Fn(f32) -> f32 {
        move |t| level * (2.0 * PI * freq * t).sin()
    }

    fn rms(samples: impl IntoIterator<Item = f32>) -> f32 {
        let (sum, count) = samples
            .into_iter()
            .fold((0.0, 0), |(sum, count), s| (sum + s * s, count + 1));
        (sum / count as f32).sqrt()
    }

    #[test]
    fn untouched_settings_leave_the_music_unchanged() {
        let wave = |t: f32| (tone(440.0, 0.9)(t), tone(660.0, 1.0)(t));
        let (left, right) = run(EqDspParams::default(), wave);
        for n in 0..44100 {
            assert_eq!((left[n], right[n]), wave(n as f32 / 44100.0));
        }
    }

    #[test]
    fn preamp_changes_loudness_only_while_the_eq_is_on() {
        let level = |preamp_db: f32, enabled: bool| {
            let params = EqDspParams { preamp_db, enabled, ..Default::default() };
            let (left, _) = run(params, |t| (tone(440.0, 0.2)(t), 0.0));
            20.0 * (rms(left) / (0.2 / 2.0_f32.sqrt())).log10()
        };
        assert!((level(6.0, true) - 6.0).abs() < 0.1);
        assert!((level(-12.0, true) + 12.0).abs() < 0.1);
        assert!(level(12.0, false).abs() < 0.01);
    }

    #[test]
    fn a_loud_preamp_is_turned_down_instead_of_clipped() {
        let params = EqDspParams { preamp_db: 12.0, ..Default::default() };
        let (left, _) = run(params, |t| (tone(440.0, 0.9)(t), tone(440.0, 0.9)(t)));
        let settled = &left[22050..];
        assert!(settled.iter().all(|s| s.abs() <= 1.0));
        // Cắt cụt ở mức này thì khoảng 80% số mẫu dính ở đỉnh, sóng sin là 9%.
        let at_peak = settled.iter().filter(|s| s.abs() > 0.99).count();
        assert!((at_peak as f32) < settled.len() as f32 * 0.2, "{at_peak}");
    }

    #[test]
    fn spatial_3d_widens_the_sound_but_keeps_the_centre() {
        let params = || EqDspParams { spatial_3d: true, ..Default::default() };
        let side = |(left, right): &(Vec<f32>, Vec<f32>)| {
            rms(left.iter().zip(right).map(|(l, r)| (l - r) / 2.0))
        };
        // Cả hai kênh giống hệt nhau, như bài thu mono.
        let mono = run(params(), |t| (tone(900.0, 0.3)(t), tone(900.0, 0.3)(t)));
        assert!(side(&mono) > 0.02, "{}", side(&mono));
        for n in 0..44100 {
            let sum = (mono.0[n] + mono.1[n]) / 2.0;
            assert!((sum - tone(900.0, 0.3)(n as f32 / 44100.0)).abs() < 1e-4);
        }
        // Âm trầm ở lại giữa.
        let bass = run(params(), |t| (tone(50.0, 0.3)(t), tone(50.0, 0.3)(t)));
        assert!(side(&bass) < side(&mono));
        // Phần vốn đã khác nhau giữa hai tai thì rộng thêm.
        let wide = run(params(), |t| (tone(2000.0, 0.2)(t), -tone(2000.0, 0.2)(t)));
        assert!(side(&wide) > 0.2 / 2.0_f32.sqrt() * 1.5);
    }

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
        assert!((10..=15).contains(&peak_idx), "unexpected peak band {peak_idx}");
        assert!(peak_val > 0.7);
    }
}
