use crate::models::{SearchResult, Track, TrackSource};

pub fn format_duration(secs: f64) -> String {
    if !secs.is_finite() || secs < 0.0 {
        return "0:00".to_string();
    }
    let total = secs.floor() as u64;
    let hours = total / 3600;
    let mins = (total % 3600) / 60;
    let rem = total % 60;
    if hours > 0 {
        format!("{hours}:{mins:02}:{rem:02}")
    } else {
        format!("{mins}:{rem:02}")
    }
}

pub fn source_badge_label(source: &TrackSource) -> &'static str {
    match source {
        TrackSource::YouTube => "YT",
        TrackSource::Audius => "320K",
        TrackSource::SoundCloud => "SC",
        TrackSource::Local => "LOCAL",
    }
}

pub fn search_result_to_track(res: SearchResult) -> Track {
    let prefix = match res.source {
        TrackSource::YouTube => "yt",
        TrackSource::Audius => "aud",
        TrackSource::SoundCloud => "sc",
        TrackSource::Local => "loc",
    };
    Track {
        id: format!("{prefix}_{}", res.url_or_id),
        title: res.title,
        artist: res.artist,
        album: res.album,
        duration_secs: res.duration_secs,
        path_or_url: res.url_or_id,
        cover_art: res.thumbnail,
        source: res.source,
        file_size_bytes: None,
    }
}

#[derive(Debug, Default, Clone)]
pub struct QueueNavigator {
    pub tracks: Vec<Track>,
    pub current_index: Option<usize>,
}

impl QueueNavigator {
    pub fn set_queue_and_play(&mut self, tracks: Vec<Track>, index: usize) -> Option<Track> {
        if index >= tracks.len() {
            return None;
        }
        self.tracks = tracks;
        self.current_index = Some(index);
        self.tracks.get(index).cloned()
    }

    #[allow(dead_code)]
    pub fn current_track(&self) -> Option<&Track> {
        self.current_index.and_then(|idx| self.tracks.get(idx))
    }

    pub fn next_track(&mut self) -> Option<Track> {
        if self.tracks.is_empty() {
            return None;
        }
        let next_idx = match self.current_index {
            Some(idx) => (idx + 1) % self.tracks.len(),
            None => 0,
        };
        self.current_index = Some(next_idx);
        self.tracks.get(next_idx).cloned()
    }

    pub fn prev_track(&mut self) -> Option<Track> {
        if self.tracks.is_empty() {
            return None;
        }
        let prev_idx = match self.current_index {
            Some(0) | None => self.tracks.len().saturating_sub(1),
            Some(idx) => idx - 1,
        };
        self.current_index = Some(prev_idx);
        self.tracks.get(prev_idx).cloned()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_track(id: &str) -> Track {
        Track {
            id: id.to_string(),
            title: format!("Title {id}"),
            artist: "Ferrum".to_string(),
            album: "Alpha".to_string(),
            duration_secs: 200,
            path_or_url: "dQw4w9WgXcQ".to_string(),
            cover_art: None,
            source: TrackSource::YouTube,
            file_size_bytes: None,
        }
    }

    #[test]
    fn formats_standard_and_long_durations() {
        assert_eq!(format_duration(-5.0), "0:00");
        assert_eq!(format_duration(65.9), "1:05");
        assert_eq!(format_duration(3661.0), "1:01:01");
        assert_eq!(format_duration(36000.0), "10:00:00");
    }

    #[test]
    fn queue_navigator_advances_and_wraps() {
        let mut nav = QueueNavigator::default();
        let t1 = sample_track("1");
        let t2 = sample_track("2");
        let picked = nav.set_queue_and_play(vec![t1.clone(), t2.clone()], 0);
        assert_eq!(picked.unwrap().id, "1");
        assert_eq!(nav.next_track().unwrap().id, "2");
        assert_eq!(nav.next_track().unwrap().id, "1");
        assert_eq!(nav.prev_track().unwrap().id, "2");
    }

    #[test]
    fn converts_search_result_to_playable_track() {
        let sr = SearchResult {
            title: "Nightcall".to_string(),
            artist: "Kavinsky".to_string(),
            album: "OutRun".to_string(),
            duration_secs: 256,
            source: TrackSource::YouTube,
            url_or_id: "MV_3Dpw-BRY".to_string(),
            thumbnail: None,
        };
        let track = search_result_to_track(sr);
        assert_eq!(track.id, "yt_MV_3Dpw-BRY");
        assert_eq!(track.path_or_url, "MV_3Dpw-BRY");
        assert_eq!(source_badge_label(&track.source), "YT");
    }
}
