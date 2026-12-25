use crate::i18n::tr;
use crate::library_db::LibraryDb;
use crate::models::TrackItem;
use std::collections::HashMap;

pub const MAX_CUSTOM_SLEEP_MINUTES: u64 = 1440;

#[derive(Debug, Clone)]
pub struct EqPresetDto {
    pub id: String,
    pub label: String,
    pub gains: Vec<f32>,
}

pub fn eq_presets() -> Vec<EqPresetDto> {
    vec![
        EqPresetDto {
            id: "flat".to_string(),
            label: "Flat".to_string(),
            gains: vec![0.0; 10],
        },
        EqPresetDto {
            id: "bass_boost".to_string(),
            label: "Bass Boost".to_string(),
            gains: vec![7.0, 6.0, 4.5, 2.0, 0.0, 0.0, 0.5, 1.0, 1.5, 1.5],
        },
        EqPresetDto {
            id: "vocal".to_string(),
            label: "Vocal".to_string(),
            gains: vec![-2.0, -1.0, 0.0, 2.0, 4.5, 5.0, 4.0, 2.5, 1.0, 0.0],
        },
        EqPresetDto {
            id: "acoustic".to_string(),
            label: "Acoustic".to_string(),
            gains: vec![3.0, 2.5, 1.5, 1.0, 2.0, 1.5, 2.5, 3.0, 2.0, 1.5],
        },
        EqPresetDto {
            id: "electronic".to_string(),
            label: "Electronic".to_string(),
            gains: vec![5.5, 4.5, 2.0, 0.0, -1.5, 1.5, 3.0, 4.0, 4.5, 4.0],
        },
        EqPresetDto {
            id: "studio".to_string(),
            label: "Studio".to_string(),
            gains: vec![1.5, 1.0, 0.5, 0.0, 0.5, 1.0, 1.5, 2.0, 2.0, 1.5],
        },
        EqPresetDto {
            id: "rock".to_string(),
            label: "Rock".to_string(),
            gains: vec![4.5, 3.5, 1.5, -1.0, -0.5, 1.5, 3.0, 4.0, 4.5, 3.5],
        },
        EqPresetDto {
            id: "late_night".to_string(),
            label: "Late Night".to_string(),
            gains: vec![2.5, 2.0, 1.0, 0.5, 1.5, 1.5, 1.0, -1.0, -2.0, -3.0],
        },
    ]
}

pub fn parse_custom_sleep_minutes(hours: u32, minutes: u32) -> Option<u64> {
    let total = (hours as u64).saturating_mul(60).saturating_add(minutes as u64);
    if total == 0 {
        None
    } else {
        Some(total.min(MAX_CUSTOM_SLEEP_MINUTES))
    }
}

#[derive(Debug, Clone)]
pub struct RecapArtistDto {
    pub name: String,
    pub plays: u32,
    pub percent: u32,
}

#[derive(Debug, Clone)]
pub struct RecapTrackDto {
    pub id: String,
    pub title: String,
    pub artist: String,
    pub plays: u32,
}

#[derive(Debug, Clone)]
pub struct RecapSummaryDto {
    pub total_plays: u32,
    pub estimated_minutes: u64,
    pub favorites_count: u32,
    pub albums_count: u32,
    pub vibe_label: String,
    pub top_artists: Vec<RecapArtistDto>,
    pub top_tracks: Vec<RecapTrackDto>,
}

pub fn compute_recap_from_tracks(
    history: &[TrackItem],
    favorites_count: usize,
    albums_count: usize,
) -> RecapSummaryDto {
    let total_plays = history.len();
    let mut artist_counts: HashMap<String, (String, u32)> = HashMap::new();
    let mut track_counts: HashMap<String, RecapTrackDto> = HashMap::new();
    let mut sampled_secs: u64 = 0;
    let mut sampled_count: u64 = 0;

    for tr in history {
        let title = if tr.title.trim().is_empty() {
            "Unknown Track"
        } else {
            tr.title.trim()
        };
        let artist = if tr.artist.trim().is_empty() {
            "Unknown Artist"
        } else {
            tr.artist.trim()
        };
        if tr.duration_secs > 0 && tr.duration_secs < 7200 {
            sampled_secs = sampled_secs.saturating_add(tr.duration_secs);
            sampled_count = sampled_count.saturating_add(1);
        }
        let artist_low = artist.to_lowercase();
        if artist_low != "unknown" && artist_low != "unknown artist" && artist_low != "local audio"
        {
            let entry = artist_counts
                .entry(artist_low)
                .or_insert_with(|| (artist.to_string(), 0));
            entry.1 += 1;
        }
        let key = if !tr.id.trim().is_empty() {
            tr.id.trim().to_string()
        } else {
            format!("{}__{}", title.to_lowercase(), artist.to_lowercase())
        };
        let t_entry = track_counts.entry(key.clone()).or_insert_with(|| RecapTrackDto {
            id: key,
            title: title.to_string(),
            artist: artist.to_string(),
            plays: 0,
        });
        t_entry.plays += 1;
    }

    let mut artists: Vec<(String, u32)> = artist_counts.into_values().collect();
    artists.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    artists.truncate(5);
    let max_artist_plays = artists.first().map(|a| a.1).unwrap_or(1).max(1);
    let top_artists = artists
        .into_iter()
        .map(|(name, plays)| RecapArtistDto {
            name,
            plays,
            percent: ((plays * 100) / max_artist_plays).clamp(18, 100),
        })
        .collect();

    let mut top_tracks: Vec<RecapTrackDto> = track_counts.into_values().collect();
    top_tracks.sort_by(|a, b| b.plays.cmp(&a.plays).then_with(|| a.title.cmp(&b.title)));
    top_tracks.truncate(5);

    let avg_secs = if sampled_count > 0 {
        sampled_secs as f64 / sampled_count as f64
    } else {
        215.0
    };
    let estimated_minutes = ((total_plays as f64 * avg_secs) / 60.0).round() as u64;
    let vibe_label = if total_plays >= 20 {
        tr("Night Owl · Nghe sâu", "Night Owl · Deep listening").to_string()
    } else if total_plays >= 5 {
        tr("All-Day Explorer · Khám phá", "All-Day Explorer · Discovering").to_string()
    } else {
        tr("Fresh Agent · Khởi động", "Fresh Agent · Warming up").to_string()
    };

    RecapSummaryDto {
        total_plays: total_plays as u32,
        estimated_minutes,
        favorites_count: favorites_count as u32,
        albums_count: albums_count as u32,
        vibe_label,
        top_artists,
        top_tracks,
    }
}

pub fn compute_recap_from_db(albums_count: usize) -> Result<RecapSummaryDto, String> {
    let db = LibraryDb::open_default()?;
    let history = db.get_history(200)?;
    let favorites = db.get_favorites()?;
    Ok(compute_recap_from_tracks(
        &history,
        favorites.len(),
        albums_count,
    ))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::TrackSource;

    fn sample(id: &str, artist: &str, dur: u64) -> TrackItem {
        TrackItem {
            id: id.to_string(),
            title: format!("Track {id}"),
            artist: artist.to_string(),
            album: "Test".to_string(),
            duration_secs: dur,
            path_or_url: id.to_string(),
            cover_art: None,
            source: TrackSource::YouTube,
            file_size_bytes: None,
        }
    }

    #[test]
    fn eq_presets_all_have_10_bands() {
        let list = eq_presets();
        assert_eq!(list.len(), 8);
        assert!(list.iter().all(|p| p.gains.len() == 10));
    }

    #[test]
    fn clamps_custom_sleep_timer_to_24h() {
        assert_eq!(parse_custom_sleep_minutes(0, 0), None);
        assert_eq!(parse_custom_sleep_minutes(1, 30), Some(90));
        assert_eq!(parse_custom_sleep_minutes(30, 0), Some(1440));
    }

    #[test]
    fn computes_recap_top_artists_and_minutes() {
        let history = vec![
            sample("1", "Kavinsky", 240),
            sample("2", "Kavinsky", 240),
            sample("3", "Daft Punk", 180),
        ];
        let recap = compute_recap_from_tracks(&history, 2, 1);
        assert_eq!(recap.total_plays, 3);
        assert_eq!(recap.favorites_count, 2);
        assert_eq!(recap.albums_count, 1);
        assert_eq!(recap.top_artists[0].name, "Kavinsky");
        assert_eq!(recap.top_artists[0].plays, 2);
        assert_eq!(recap.estimated_minutes, 11);
    }
}
