//! Chấm điểm trên các phiên nghe mà mô hình chưa thấy: cho nửa đầu phiên, đoán nửa sau.

use crate::listens::Song;
use spytify_ai_model::{artist_key, recommend, song_key, Catalog, Query, Seed};
use std::collections::{HashMap, HashSet};

const SHOWN: usize = 20;
const PER_ARTIST: usize = 3;
const MAX_SEEDS: usize = 10;

#[derive(Default)]
pub struct Score {
    cases: usize,
    hits: usize,
    recall: f64,
}

impl Score {
    fn add(&mut self, shown: &[u32], wanted: &HashSet<u32>) {
        if wanted.is_empty() {
            return;
        }
        let right = shown.iter().filter(|i| wanted.contains(i)).count();
        self.cases += 1;
        self.hits += usize::from(right > 0);
        self.recall += right as f64 / wanted.len().min(SHOWN) as f64;
    }
}

impl std::fmt::Display for Score {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
        let n = self.cases.max(1) as f64;
        write!(f, "trúng {:5.1}%  recall {:5.2}%  ({} phiên)", self.hits as f64 / n * 100.0, self.recall / n * 100.0, self.cases)
    }
}

/// So ba cách. Cột "nghệ sĩ khác" chỉ tính bài của nghệ sĩ chưa có trong nửa đầu, tức là khám phá thật.
pub fn compare(catalog: &Catalog, songs: &[Song], tests: &[Vec<u32>], only: impl Fn(&[u32]) -> bool) -> String {
    let index: HashMap<String, u32> =
        songs.iter().enumerate().map(|(i, s)| (song_key(&s.title, &s.artist), i as u32)).collect();
    // Kho đã xếp theo độ phổ biến.
    let popular: Vec<u32> = (0..catalog.len())
        .filter_map(|i| index.get(&song_key(catalog.title(i), catalog.artist(i))).copied())
        .collect();
    let artists: Vec<String> = songs.iter().map(|s| artist_key(&s.artist)).collect();
    let mut by_artist: HashMap<&str, Vec<u32>> = HashMap::new();
    for song in &popular {
        by_artist.entry(&artists[*song as usize]).or_default().push(*song);
    }

    let names = ["AI", "Cùng nghệ sĩ", "Phổ biến nhất"];
    let mut scores: [[Score; 2]; 3] = Default::default();
    for session in tests.iter().filter(|s| only(s)) {
        let (first, second) = session.split_at(session.len() / 2);
        let mut heard: Vec<u32> = Vec::new();
        for song in first.iter().rev() {
            if !heard.contains(song) && heard.len() < MAX_SEEDS {
                heard.push(*song);
            }
        }
        let wanted: HashSet<u32> = second.iter().copied().filter(|s| !first.contains(s)).collect();
        let known: HashSet<&str> = first.iter().map(|s| artists[*s as usize].as_str()).collect();
        let new_artists: HashSet<u32> =
            wanted.iter().copied().filter(|s| !known.contains(artists[*s as usize].as_str())).collect();

        let seeds: Vec<Seed> = heard
            .iter()
            .map(|s| Seed { title: &songs[*s as usize].title, artist: &songs[*s as usize].artist })
            .collect();
        let found = recommend(catalog, &Query { seeds: &seeds, exclude: &[], limit: SHOWN, per_artist: PER_ARTIST });
        let ai: Vec<u32> = found
            .picks
            .iter()
            .filter_map(|p| index.get(&song_key(catalog.title(p.index), catalog.artist(p.index))).copied())
            .collect();

        let mut same: Vec<u32> = Vec::new();
        for rank in 0..SHOWN {
            for seed in &heard {
                let next = by_artist.get(artists[*seed as usize].as_str()).and_then(|list| list.get(rank));
                if let Some(song) = next.filter(|s| same.len() < SHOWN && !first.contains(s) && !same.contains(s)) {
                    same.push(*song);
                }
            }
        }
        let top: Vec<u32> = popular.iter().copied().filter(|s| !first.contains(s)).take(SHOWN).collect();
        for (score, shown) in scores.iter_mut().zip([ai, same, top]) {
            score[0].add(&shown, &wanted);
            score[1].add(&shown, &new_artists);
        }
    }
    names
        .iter()
        .zip(&scores)
        .map(|(name, [all, new])| format!("  {name:<14} mọi bài: {all}\n  {:<14} nghệ sĩ khác: {new}\n", ""))
        .collect()
}
