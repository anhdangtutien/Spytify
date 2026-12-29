use crate::catalog::{quantize, Catalog};
use std::collections::HashMap;

/// Số bài gần nhất được xét kỹ trước khi chọn.
const SHORTLIST: usize = 400;
/// Bài gốc cách bài mới nhất càng xa thì càng nhẹ.
const AGE_DECAY: f32 = 0.85;

pub struct Seed<'a> {
    pub title: &'a str,
    pub artist: &'a str,
}

pub struct Query<'a> {
    /// Bài vừa nghe hoặc bài mẫu, mới nhất trước.
    pub seeds: &'a [Seed<'a>],
    /// Bài không được gợi ý lại.
    pub exclude: &'a [Seed<'a>],
    pub limit: usize,
    pub per_artist: usize,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Pick {
    pub index: usize,
    pub score: f32,
}

#[derive(Debug, Default)]
pub struct Recommendation {
    /// Số bài gốc có trong kho. Bằng 0 thì `picks` rỗng, app dùng cách gợi ý cũ.
    pub matched: usize,
    pub picks: Vec<Pick>,
}

fn dot(a: &[i8], b: &[u8]) -> i32 {
    a.iter().zip(b).map(|(x, y)| i32::from(*x) * i32::from(*y as i8)).sum()
}

pub fn recommend(catalog: &Catalog, query: &Query) -> Recommendation {
    let mut seeds: Vec<usize> = Vec::new();
    for seed in query.seeds {
        if let Some(index) = catalog.find(seed.title, seed.artist) {
            if !seeds.contains(&index) {
                seeds.push(index);
            }
        }
    }
    if seeds.is_empty() {
        return Recommendation::default();
    }

    let mut center = vec![0f32; catalog.dim()];
    let mut weight = 1.0;
    for seed in &seeds {
        for (sum, v) in center.iter_mut().zip(catalog.vector(*seed)) {
            *sum += f32::from(*v as i8) * weight;
        }
        weight *= AGE_DECAY;
    }
    let center = quantize(&center);
    let mut near: Vec<(i32, usize)> = catalog
        .vectors()
        .chunks_exact(catalog.dim())
        .enumerate()
        .map(|(index, vector)| (dot(&center, vector), index))
        .collect();
    if near.len() > SHORTLIST {
        near.select_nth_unstable_by(SHORTLIST, |a, b| b.cmp(a));
        near.truncate(SHORTLIST);
    }

    let mut hidden = seeds.clone();
    hidden.extend(query.exclude.iter().filter_map(|s| catalog.find(s.title, s.artist)));
    let mut ranked: Vec<Pick> = near
        .into_iter()
        .filter(|(_, index)| !hidden.contains(index))
        .map(|(to_center, index)| {
            let vector = catalog.vector(index);
            // Gu trộn nhiều dòng nhạc thì điểm giữa không giống dòng nào, nên xét cả bài gốc gần nhất.
            let to_seed = seeds
                .iter()
                .map(|seed| {
                    let seed = catalog.vector(*seed);
                    seed.iter().zip(vector).map(|(a, b)| i32::from(*a as i8) * i32::from(*b as i8)).sum()
                })
                .max()
                .unwrap_or(0i32);
            Pick { index, score: (to_center + to_seed) as f32 / (2.0 * 127.0 * 127.0) }
        })
        .collect();
    ranked.sort_by(|a, b| b.score.total_cmp(&a.score).then(a.index.cmp(&b.index)));

    let mut from_artist: HashMap<u32, usize> = HashMap::new();
    ranked.retain(|pick| {
        let count = from_artist.entry(catalog.artist_id(pick.index)).or_default();
        *count += 1;
        *count <= query.per_artist
    });
    ranked.truncate(query.limit);
    Recommendation { matched: seeds.len(), picks: ranked }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::Entry;

    fn catalog() -> Catalog {
        let song = |title: &str, artist: &str, x: f32, y: f32| Entry {
            title: title.into(),
            artist: artist.into(),
            plays: 1,
            vector: vec![x, y],
        };
        let entries = vec![
            song("Ballad 1", "An", 1.0, 0.0),
            song("Ballad 2", "An", 0.99, 0.1),
            song("Ballad 3", "An", 0.98, 0.1),
            song("Ballad 4", "Bình", 0.9, 0.2),
            song("Rock 1", "Chi", 0.0, 1.0),
        ];
        Catalog::open(Catalog::build(entries, 2)).unwrap()
    }

    fn titles(catalog: &Catalog, query: &Query) -> Vec<String> {
        recommend(catalog, query).picks.iter().map(|p| catalog.title(p.index).to_string()).collect()
    }

    #[test]
    fn close_songs_come_first_without_the_seed_and_with_few_per_artist() {
        let catalog = catalog();
        let seeds = [Seed { title: "Ballad 1", artist: "An" }];
        let query = Query { seeds: &seeds, exclude: &[], limit: 3, per_artist: 1 };
        assert_eq!(titles(&catalog, &query), ["Ballad 2", "Ballad 4", "Rock 1"]);
    }

    #[test]
    fn excluded_songs_stay_out() {
        let catalog = catalog();
        let seeds = [Seed { title: "Ballad 1", artist: "An" }];
        let exclude = [Seed { title: "Ballad 2", artist: "An" }];
        let query = Query { seeds: &seeds, exclude: &exclude, limit: 1, per_artist: 5 };
        assert_eq!(titles(&catalog, &query), ["Ballad 3"]);
    }

    #[test]
    fn unknown_seeds_give_nothing() {
        let seeds = [Seed { title: "Lạ", artist: "Hoắc" }];
        let found = recommend(&catalog(), &Query { seeds: &seeds, exclude: &[], limit: 3, per_artist: 1 });
        assert_eq!((found.matched, found.picks.len()), (0, 0));
    }
}
