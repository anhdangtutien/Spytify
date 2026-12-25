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
        assert!((10..=15).contains(&peak_idx), "unexpected peak band {peak_idx}");
        assert!(peak_val > 0.7);
    }
}
