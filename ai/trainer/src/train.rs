//! Item2vec: hai bài hay được nghe gần nhau thì có vector gần nhau.

use std::sync::atomic::{AtomicU32, AtomicUsize, Ordering::Relaxed};

#[derive(Clone, Debug)]
pub struct Settings {
    pub dim: usize,
    pub epochs: usize,
    pub window: usize,
    pub negatives: usize,
    pub rate: f32,
    /// Mức bớt bài quá phổ biến.
    pub sample: f64,
    /// Mức ưu tiên bài phổ biến khi lấy cặp sai.
    pub noise_power: f64,
    pub threads: usize,
}

/// xorshift64*: đủ ngẫu nhiên cho việc lấy mẫu, chạy lại cho cùng dãy số.
struct Random(u64);

impl Random {
    fn next(&mut self) -> u64 {
        self.0 ^= self.0 >> 12;
        self.0 ^= self.0 << 25;
        self.0 ^= self.0 >> 27;
        self.0.wrapping_mul(0x2545_F491_4F6C_DD1D)
    }
    fn below(&mut self, limit: usize) -> usize {
        (((self.next() >> 32) * limit as u64) >> 32) as usize
    }
    fn unit(&mut self) -> f64 {
        (self.next() >> 11) as f64 / (1u64 << 53) as f64
    }
}

/// Các luồng ghi chung không khóa (Hogwild). Mất vài lần cập nhật không ảnh hưởng kết quả.
struct Matrix(Vec<AtomicU32>);

impl Matrix {
    fn get(&self, at: usize) -> f32 {
        f32::from_bits(self.0[at].load(Relaxed))
    }
    fn add(&self, at: usize, delta: f32) {
        self.0[at].store((self.get(at) + delta).to_bits(), Relaxed);
    }
}

/// `sessions` chỉ chứa số thứ tự nhỏ hơn `counts.len()`.
pub fn train(sessions: &[Vec<u32>], counts: &[u32], s: &Settings) -> Vec<Vec<f32>> {
    let songs = counts.len();
    let mut random = Random(0x5359_5450_5946_5931);
    let input = Matrix(
        (0..songs * s.dim)
            .map(|_| AtomicU32::new((((random.unit() - 0.5) / s.dim as f64) as f32).to_bits()))
            .collect(),
    );
    let output = Matrix((0..songs * s.dim).map(|_| AtomicU32::new(0)).collect());

    let total: f64 = counts.iter().map(|c| f64::from(*c)).sum();
    let keep: Vec<f64> = counts
        .iter()
        .map(|c| (s.sample * total / f64::from(*c).max(1.0)).sqrt().min(1.0))
        .collect();
    let mut sum = 0.0;
    let noise: Vec<f64> = counts
        .iter()
        .map(|c| {
            sum += f64::from(*c).powf(s.noise_power);
            sum
        })
        .collect();
    // Bảng tra sẵn nhanh hơn tìm nhị phân ở mỗi lần lấy mẫu.
    let size = (songs * 20).clamp(1 << 16, 1 << 24);
    let mut song = 0;
    let table: Vec<u32> = (0..size)
        .map(|i| {
            let target = (i as f64 + 0.5) / size as f64 * sum;
            while noise[song] < target && song + 1 < songs {
                song += 1;
            }
            song as u32
        })
        .collect();

    const BATCH: usize = 256;
    let jobs = sessions.len().div_ceil(BATCH) * s.epochs;
    let next = AtomicUsize::new(0);
    let finished = AtomicUsize::new(0);
    let report_every = (jobs / 20).max(1);
    let started = std::time::Instant::now();
    std::thread::scope(|scope| {
        for thread in 0..s.threads {
            let (input, output, keep, table, next, finished) = (&input, &output, &keep, &table, &next, &finished);
            scope.spawn(move || {
                let mut random = Random(0x9E37_79B9_7F4A_7C15 ^ ((thread as u64 + 1) << 17));
                let mut change = vec![0f32; s.dim];
                loop {
                    let job = next.fetch_add(1, Relaxed);
                    if job >= jobs {
                        break;
                    }
                    let rate = s.rate * (1.0 - job as f32 / jobs as f32).max(0.02);
                    let from = job % sessions.len().div_ceil(BATCH) * BATCH;
                    for session in &sessions[from..(from + BATCH).min(sessions.len())] {
                        let kept: Vec<u32> =
                            session.iter().copied().filter(|i| random.unit() < keep[*i as usize]).collect();
                        for (at, song) in kept.iter().enumerate() {
                            let reach = 1 + random.below(s.window);
                            for other in at.saturating_sub(reach)..(at + reach + 1).min(kept.len()) {
                                if other == at || kept[other] == *song {
                                    continue;
                                }
                                let a = *song as usize * s.dim;
                                change.fill(0.0);
                                for n in 0..=s.negatives {
                                    let (target, label) = if n == 0 {
                                        (kept[other], 1.0)
                                    } else {
                                        let wrong = table[random.below(table.len())];
                                        if wrong == kept[other] || wrong == *song {
                                            continue;
                                        }
                                        (wrong, 0.0)
                                    };
                                    let b = target as usize * s.dim;
                                    let score: f32 = (0..s.dim).map(|d| input.get(a + d) * output.get(b + d)).sum();
                                    let step = (label - 1.0 / (1.0 + (-score).exp())) * rate;
                                    for (d, change) in change.iter_mut().enumerate() {
                                        *change += step * output.get(b + d);
                                        output.add(b + d, step * input.get(a + d));
                                    }
                                }
                                for (d, change) in change.iter().enumerate() {
                                    input.add(a + d, *change);
                                }
                            }
                        }
                    }
                    let done = finished.fetch_add(1, Relaxed) + 1;
                    if jobs >= 20 && (done % report_every == 0 || done == jobs) {
                        let pct = done * 100 / jobs;
                        eprintln!("  Huấn luyện: {:3}% ({:.0}s)", pct, started.elapsed().as_secs_f32());
                    }
                }
            });
        }
    });
    (0..songs).map(|i| (0..s.dim).map(|d| input.get(i * s.dim + d)).collect()).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn songs_heard_together_end_up_close() {
        // Hai nhóm 10 bài không bao giờ được nghe chung.
        let mut random = Random(7);
        let sessions: Vec<Vec<u32>> = (0..4000)
            .map(|i| (0..8).map(|_| (random.below(10) + if i % 2 == 0 { 0 } else { 10 }) as u32).collect())
            .collect();
        let settings = Settings {
            dim: 16, epochs: 5, window: 3, negatives: 5, rate: 0.05, sample: 1.0, noise_power: 0.75, threads: 2,
        };
        let vectors = train(&sessions, &[1600; 20], &settings);
        let cosine = |a: usize, b: usize| {
            let dot = |x: &[f32], y: &[f32]| x.iter().zip(y).map(|(p, q)| p * q).sum::<f32>();
            let (x, y) = (&vectors[a], &vectors[b]);
            dot(x, y) / (dot(x, x) * dot(y, y)).sqrt()
        };
        assert!(cosine(0, 5) > cosine(0, 15) + 0.5, "{} {}", cosine(0, 5), cosine(0, 15));
    }
}
