use crate::i18n::tr;
use crate::library_db::{LibraryDb, Play};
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
    /// Bìa của bài được nghe nhiều nhất của nghệ sĩ này.
    pub cover_art: Option<String>,
}

#[derive(Debug, Clone)]
pub struct RecapTrackDto {
    pub id: String,
    pub title: String,
    pub artist: String,
    pub cover_art: Option<String>,
    pub plays: u32,
}

#[derive(Debug, Clone)]
pub struct RecapSummaryDto {
    pub total_plays: u32,
    pub estimated_minutes: u32,
    pub favorites_count: u32,
    pub top_artists: Vec<RecapArtistDto>,
    pub top_tracks: Vec<RecapTrackDto>,
    /// Số lượt nghe theo giờ trên đồng hồ của người dùng, từ 0 đến 23 giờ.
    pub plays_by_hour: Vec<u32>,
}

/// `utc_offset_minutes` là độ lệch múi giờ của người dùng so với UTC.
fn compute_recap(plays: &[Play], favorites_count: usize, utc_offset_minutes: i32) -> RecapSummaryDto {
    const TOP: usize = 5;
    const HOUR_MS: i64 = 3_600_000;
    let mut tracks: HashMap<&str, RecapTrackDto> = HashMap::new();
    let mut plays_by_hour = vec![0; 24];
    let mut known_secs = 0;
    let mut known_plays = 0;

    for play in plays {
        let entry = tracks.entry(&play.track_id).or_insert_with(|| RecapTrackDto {
            id: play.track_id.clone(),
            title: String::new(),
            artist: String::new(),
            cover_art: None,
            plays: 0,
        });
        // Lượt mới nhất có tên và bìa đúng nhất.
        entry.title = play.title.trim().to_string();
        entry.artist = play.artist.trim().to_string();
        if play.cover_art.as_deref().is_some_and(|c| !c.is_empty()) {
            entry.cover_art = play.cover_art.clone();
        }
        entry.plays += 1;
        if (1..7200).contains(&play.duration_secs) {
            known_secs += play.duration_secs;
            known_plays += 1;
        }
        let local = play.listened_at_ms + i64::from(utc_offset_minutes) * 60_000;
        plays_by_hour[(local.div_euclid(HOUR_MS)).rem_euclid(24) as usize] += 1;
    }

    let mut top_tracks: Vec<RecapTrackDto> = tracks.into_values().collect();
    top_tracks.sort_by(|a, b| b.plays.cmp(&a.plays).then_with(|| a.title.cmp(&b.title)));

    let mut artists: HashMap<String, RecapArtistDto> = HashMap::new();
    for track in &top_tracks {
        let key = track.artist.to_lowercase();
        if matches!(key.as_str(), "" | "unknown" | "unknown artist" | "local audio") {
            continue;
        }
        let entry = artists.entry(key).or_insert_with(|| RecapArtistDto {
            name: track.artist.clone(),
            plays: 0,
            cover_art: None,
        });
        entry.plays += track.plays;
        if entry.cover_art.is_none() {
            entry.cover_art = track.cover_art.clone();
        }
    }
    let mut top_artists: Vec<RecapArtistDto> = artists.into_values().collect();
    top_artists.sort_by(|a, b| b.plays.cmp(&a.plays).then_with(|| a.name.cmp(&b.name)));
    top_artists.truncate(TOP);
    top_tracks.truncate(TOP);

    // Lượt không rõ độ dài tính theo độ dài trung bình của các lượt còn lại.
    let average_secs = if known_plays > 0 {
        known_secs as f64 / f64::from(known_plays)
    } else {
        215.0
    };
    RecapSummaryDto {
        total_plays: plays.len() as u32,
        estimated_minutes: (plays.len() as f64 * average_secs / 60.0).round() as u32,
        favorites_count: favorites_count as u32,
        top_artists,
        top_tracks,
        plays_by_hour,
    }
}

pub fn compute_recap_from_db(utc_offset_minutes: i32) -> Result<RecapSummaryDto, String> {
    let db = LibraryDb::open_default()?;
    Ok(compute_recap(
        &db.get_plays()?,
        db.get_favorites(&crate::cloud_auth::library_owner())?.len(),
        utc_offset_minutes,
    ))
}

#[cfg(test)]
mod tests {
    use super::*;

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
    fn recap_counts_every_play_in_local_time() {
        let play = |id: &str, artist: &str, secs: u64, hour: i64| Play {
            track_id: id.to_string(),
            title: format!("Track {id}"),
            artist: artist.to_string(),
            duration_secs: secs,
            cover_art: Some(format!("{id}.jpg")),
            listened_at_ms: hour * 3_600_000,
        };
        let recap = compute_recap(
            &[
                play("1", "Kavinsky", 240, 16),
                play("1", "Kavinsky", 240, 16),
                play("2", "kavinsky", 240, 17),
                play("3", "Unknown Artist", 0, 20),
                play("4", "Daft Punk", 180, 1),
            ],
            2,
            7 * 60,
        );
        assert_eq!((recap.total_plays, recap.favorites_count), (5, 2));
        assert_eq!(recap.estimated_minutes, 19);
        assert_eq!((recap.top_tracks[0].id.as_str(), recap.top_tracks[0].plays), ("1", 2));
        assert_eq!(recap.top_artists.len(), 2);
        assert_eq!((recap.top_artists[0].name.as_str(), recap.top_artists[0].plays), ("Kavinsky", 3));
        assert_eq!(recap.top_artists[0].cover_art.as_deref(), Some("1.jpg"));
        assert_eq!((recap.plays_by_hour[23], recap.plays_by_hour[0]), (2, 1));
        assert_eq!((recap.plays_by_hour[3], recap.plays_by_hour[8]), (1, 1));
        assert_eq!(compute_recap(&[], 0, 0).total_plays, 0);
    }
}
