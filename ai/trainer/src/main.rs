//! Huấn luyện mô hình gợi ý nhạc.
//!
//! spytify-ai-trainer train <file mô hình> <file .parquet>...
//! spytify-ai-trainer similar <file mô hình> "Tên bài" "Nghệ sĩ" ["Tên bài" "Nghệ sĩ"]...

mod listens;
mod measure;
mod train;

use listens::Listens;
use spytify_ai_model::{is_vietnamese, recommend, Catalog, Entry, Query, Seed};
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

fn train_model(model: &str, files: &[&str]) -> Result<(), Box<dyn Error>> {
    let min_plays: u32 = setting("MIN_PLAYS", 10);
    let max_songs: usize = setting("MAX_SONGS", 60_000);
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

    let mut listens = Listens::default();
    for file in files {
        eprintln!("{file}: {} lượt nghe", listens.read_parquet(Path::new(file))?);
    }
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
    let mut kept: Vec<u32> = (0..songs.len() as u32).filter(|i| counts[*i as usize] >= min_plays).collect();
    kept.sort_by_key(|i| std::cmp::Reverse(counts[*i as usize]));
    kept.truncate(max_songs);
    let mut place = vec![u32::MAX; songs.len()];
    for (new, old) in kept.iter().enumerate() {
        place[*old as usize] = new as u32;
    }

    let vietnamese: Vec<bool> =
        songs.iter().map(|s| is_vietnamese(&s.title) || is_vietnamese(&s.artist)).collect();
    println!(
        "{} lượt nghe, {} người, {} bài khác nhau, {} phiên",
        rows.len(),
        rows.chunk_by(|a, b| a.0 == b.0).count(),
        songs.len(),
        sessions.len()
    );
    println!(
        "Nhạc Việt (tên có dấu): {} lượt nghe, {} bài, {} bài đủ dữ liệu",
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
