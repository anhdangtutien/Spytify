//! Huấn luyện mô hình gợi ý nhạc.
//!
//! spytify-ai-trainer train <file mô hình> <file .parquet>...
//! spytify-ai-trainer similar <file mô hình> "Tên bài" "Nghệ sĩ" ["Tên bài" "Nghệ sĩ"]...

mod listens;
mod measure;
mod train;

use listens::{scan_parquet, Listens};
use spytify_ai_model::{is_vietnamese, recommend, Catalog, Entry, Query, Seed};
use std::collections::{HashMap, HashSet};
use std::error::Error;
use std::path::Path;

/// Đặt qua biến môi trường để thử nhiều cấu hình mà không phải biên dịch lại.
fn setting<T: std::str::FromStr>(name: &str, default: T) -> T {
    std::env::var(name).ok().and_then(|v| v.parse().ok()).unwrap_or(default)
}

fn main() -> Result<(), Box<dyn Error>> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match args.iter().map(String::as_str).collect::<Vec<_>>().as_slice() {
        ["train", model, files @ ..] if !files.is_empty() => train_model(model, files),
        ["similar", model, seeds @ ..] if !seeds.is_empty() && seeds.len() % 2 == 0 => similar(model, seeds),
        _ => Err("Cách dùng: train <mô hình> <file.parquet>... | similar <mô hình> <tên bài> <nghệ sĩ>...".into()),
    }
}

/// Giữ riêng một phần chỗ cho nhạc Việt trước khi lấp phần còn lại bằng bài phổ biến toàn cầu,
/// rồi xếp lại tất cả theo độ phổ biến giảm dần.
fn select_kept(
    counts: &[u32],
    vietnamese: &[bool],
    min_plays: u32,
    vn_min_plays: u32,
    max_songs: usize,
    vn_reserve: usize,
) -> Vec<u32> {
    let mut vn: Vec<u32> = (0..counts.len() as u32)
        .filter(|&i| vietnamese[i as usize] && counts[i as usize] >= vn_min_plays)
        .collect();
    vn.sort_by_key(|&i| std::cmp::Reverse(counts[i as usize]));
    let mut other: Vec<u32> = (0..counts.len() as u32)
        .filter(|&i| !vietnamese[i as usize] && counts[i as usize] >= min_plays)
        .collect();
    other.sort_by_key(|&i| std::cmp::Reverse(counts[i as usize]));

    let take_vn = vn.len().min(vn_reserve).min(max_songs);
    let mut kept = Vec::with_capacity(max_songs.min(vn.len() + other.len()));
    kept.extend_from_slice(&vn[..take_vn]);
    let take_other = other.len().min(max_songs.saturating_sub(kept.len()));
    kept.extend_from_slice(&other[..take_other]);
    if kept.len() < max_songs && take_vn < vn.len() {
        let extra = (vn.len() - take_vn).min(max_songs - kept.len());
        kept.extend_from_slice(&vn[take_vn..take_vn + extra]);
    }
    kept.sort_by_key(|&i| std::cmp::Reverse(counts[i as usize]));
    kept
}

fn train_model(model: &str, files: &[&str]) -> Result<(), Box<dyn Error>> {
    let min_plays: u32 = setting("MIN_PLAYS", 10);
    let vn_min_plays: u32 = setting("VN_MIN_PLAYS", min_plays.min(5));
    let max_songs: usize = setting("MAX_SONGS", 60_000);
    let vn_reserve: usize = setting("VN_RESERVE", 10_000);
    let settings = train::Settings {
        dim: setting("DIM", 64),
        epochs: setting("EPOCHS", 10),
        window: setting("WINDOW", 5),
        negatives: setting("NEGATIVES", 8),
        rate: setting("RATE", 0.05),
        sample: setting("SAMPLE", 1e-4),
        noise_power: setting("NOISE_POWER", 0.75),
        threads: std::thread::available_parallelism()?.get(),
    };

    // Lượt 1: quét nhẹ để biết bài nào có thể đủ ngưỡng và ước lượng mốc chia 90/10.
    let mut raw_counts: HashMap<u128, u32> = HashMap::new();
    let mut vn_hashes: HashSet<u128> = HashSet::new();
    let mut time_samples: Vec<i64> = Vec::new();
    let mut total_rows = 0usize;
    for file in files {
        let n = scan_parquet(Path::new(file), &mut raw_counts, &mut vn_hashes, &mut time_samples, &mut total_rows)?;
        eprintln!("[Lượt 1] {file}: {n} lượt nghe");
    }
    time_samples.sort_unstable();
    let keep_all_from = time_samples
        .get(time_samples.len() * 9 / 10)
        .copied()
        .map(|t| t - 3600)
        .ok_or("Không có lượt nghe nào")?;
    let candidates: HashSet<u128> = raw_counts
        .into_iter()
        .filter(|(h, c)| *c >= min_plays || (*c >= vn_min_plays && vn_hashes.contains(h)))
        .map(|(h, _)| h)
        .collect();
    let vn_total_candidates = vn_hashes.intersection(&candidates).count();
    drop(vn_hashes);
    drop(time_samples);
    eprintln!(
        "Tổng {total_rows} lượt nghe, giữ {} bài ứng viên (trong đó {} nhạc Việt) để nạp lượt 2",
        candidates.len(),
        vn_total_candidates
    );

    // Lượt 2: chỉ nạp lượt nghe của bài ứng viên (và đủ mọi bài ở ~10% cuối để chấm điểm).
    let mut listens = Listens::default();
    for file in files {
        let kept_n = listens.read_parquet_filtered(Path::new(file), &candidates, keep_all_from)?;
        eprintln!("[Lượt 2] {file}: nạp {kept_n} lượt nghe");
    }
    drop(candidates);
    let sessions = listens.sessions();
    let songs = listens.songs;
    let rows = listens.rows;

    // Mười phần trăm phiên mới nhất để chấm điểm, không dùng khi huấn luyện.
    let mut starts: Vec<i64> = sessions.iter().map(|s| s.start).collect();
    starts.sort_unstable();
    let split = starts.get(starts.len() * 9 / 10).copied().ok_or("Không có phiên nghe nào")?;

    // Đếm theo số phiên, để một người bật một bài cả ngày không đẩy bài đó lên.
    let mut counts = vec![0u32; songs.len()];
    for session in sessions.iter().filter(|s| s.start < split) {
        let mut unique = session.songs.clone();
        unique.sort_unstable();
        unique.dedup();
        for song in unique {
            counts[song as usize] += 1;
        }
    }
    let vietnamese: Vec<bool> =
        songs.iter().map(|s| is_vietnamese(&s.title) || is_vietnamese(&s.artist)).collect();
    let kept = select_kept(&counts, &vietnamese, min_plays, vn_min_plays, max_songs, vn_reserve);
    let mut place = vec![u32::MAX; songs.len()];
    for (new, old) in kept.iter().enumerate() {
        place[*old as usize] = new as u32;
    }

    println!(
        "{} lượt nghe đã nạp (từ {} gốc), {} người, {} bài, {} phiên",
        rows.len(),
        total_rows,
        rows.chunk_by(|a, b| a.0 == b.0).count(),
        songs.len(),
        sessions.len()
    );
    println!(
        "Nhạc Việt (tên có dấu): {} lượt nghe đã nạp, {} bài, {} bài vào kho (VN_MIN_PLAYS={vn_min_plays}, VN_RESERVE={vn_reserve})",
        rows.iter().filter(|r| vietnamese[r.2 as usize]).count(),
        vietnamese.iter().filter(|v| **v).count(),
        kept.iter().filter(|i| vietnamese[**i as usize]).count()
    );

    let mut learning = Vec::new();
    let mut tests = Vec::new();
    for session in &sessions {
        if session.start < split {
            let known: Vec<u32> =
                session.songs.iter().map(|s| place[*s as usize]).filter(|s| *s != u32::MAX).collect();
            if known.len() >= 2 {
                learning.push(known);
            }
        } else if session.songs.len() >= 6 {
            tests.push(session.songs.clone());
        }
    }
    println!("Huấn luyện {} phiên, {} bài, {settings:?}", learning.len(), kept.len());
    let kept_counts: Vec<u32> = kept.iter().map(|i| counts[*i as usize]).collect();
    let started = std::time::Instant::now();
    let vectors = train::train(&learning, &kept_counts, &settings);
    println!("Xong sau {:.0} giây", started.elapsed().as_secs_f32());

    let entries = kept
        .iter()
        .zip(vectors)
        .map(|(old, vector)| Entry {
            title: songs[*old as usize].title.clone(),
            artist: songs[*old as usize].artist.clone(),
            plays: counts[*old as usize],
            vector,
        })
        .collect();
    let bytes = Catalog::build(entries, settings.dim);
    std::fs::write(model, &bytes)?;
    println!("Đã lưu {model}, {:.1} MB", bytes.len() as f32 / 1e6);

    let catalog = Catalog::open(bytes)?;
    // Lấy rải đều cho nhanh, đủ nhiều để sai số nhỏ.
    let every = tests.len().div_ceil(setting("TESTS", 5000)).max(1);
    let sample: Vec<Vec<u32>> = tests.iter().step_by(every).cloned().collect();
    println!("Tất cả phiên thử:\n{}", measure::compare(&catalog, &songs, &sample, |_| true));
    let has_vietnamese = |s: &[u32]| s.iter().filter(|i| vietnamese[**i as usize]).count() * 2 >= s.len();
    println!("Phiên nghe nhạc Việt:\n{}", measure::compare(&catalog, &songs, &tests, has_vietnamese));
    Ok(())
}

fn similar(model: &str, seeds: &[&str]) -> Result<(), Box<dyn Error>> {
    let catalog = Catalog::open(std::fs::read(model)?)?;
    let seeds: Vec<Seed> = seeds.chunks_exact(2).map(|s| Seed { title: s[0], artist: s[1] }).collect();
    let started = std::time::Instant::now();
    let found = recommend(&catalog, &Query { seeds: &seeds, exclude: &[], limit: 15, per_artist: 2 });
    println!("Có {}/{} bài gốc trong kho, {:?}", found.matched, seeds.len(), started.elapsed());
    for pick in found.picks {
        println!("{:.2}  {} - {}", pick.score, catalog.title(pick.index), catalog.artist(pick.index));
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn vietnamese_songs_keep_reserved_slots() {
        // 4 bài quốc tế phổ biến hơn 2 bài nhạc Việt, nhưng tổng kho chỉ cho 4 bài với 2 slot nhạc Việt.
        let counts = [500, 400, 300, 200, 12, 6, 3];
        let vietnamese = [false, false, false, false, true, true, true];
        let kept = select_kept(&counts, &vietnamese, 10, 5, 4, 2);
        // Giữ 2 bài nhạc Việt (>=5) là index 4, 5 và 2 bài quốc tế lớn nhất là 0, 1; xếp giảm dần theo counts.
        assert_eq!(kept, vec![0, 1, 4, 5]);
    }
}
