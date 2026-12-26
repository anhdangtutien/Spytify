//! Theo dõi bài đang phát ngay trong luồng âm thanh: báo trạng thái cho giao diện,
//! nhận ra lúc một bài được tính là đã nghe, và hẹn giờ tắt.
//! Nhờ vậy các phần này vẫn chạy đúng khi cửa sổ bị ẩn.

use crate::audio_engine::PlaybackSnapshot;
use crate::models::TrackItem;
use std::sync::{Mutex, MutexGuard, PoisonError};
use std::time::{Duration, Instant};

/// Nghe tới mốc này thì bài được ghi vào lịch sử.
const PLAYED_AFTER_SECS: f64 = 5.0;
/// Nhịp báo vị trí phát khi cửa sổ đang hiện và khi bị ẩn. Khi hiện thì báo ở mỗi vòng
/// của luồng âm thanh (80 ms) để lời karaoke chạy khớp.
const VISIBLE_INTERVAL: Duration = Duration::from_millis(75);
const HIDDEN_INTERVAL: Duration = Duration::from_secs(1);
/// Vị trí lệch quá mức này so với dự tính nghĩa là vừa tua.
const POSITION_JUMP_SECS: f64 = 1.0;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SleepModeDto {
    Off,
    Duration,
    EndOfTrack,
    EndOfAlbum,
}

#[derive(Debug, Clone)]
pub struct PlaybackEventDto {
    pub snapshot: PlaybackSnapshot,
    /// Bài vừa nghe đủ lâu để ghi vào lịch sử.
    pub played_track: Option<TrackItem>,
    /// Hẹn giờ tắt vừa tới, nhạc đã dừng.
    pub sleep_fired: bool,
}

/// Trả về `false` khi giao diện không còn nghe nữa.
type Listener = Box<dyn Fn(PlaybackEventDto) -> bool + Send>;

#[derive(Clone, Copy)]
enum Sleep {
    Off,
    At(Instant),
    EndOfTrack,
    EndOfAlbum,
}

struct State {
    listener: Option<Listener>,
    visible: bool,
    last_sent: Option<(PlaybackSnapshot, Instant)>,
    play_counted: bool,
    sleep: Sleep,
    sleep_fired: bool,
}

pub struct PlaybackTracker {
    state: Mutex<State>,
}

impl Default for PlaybackTracker {
    fn default() -> Self {
        Self {
            state: Mutex::new(State {
                listener: None,
                visible: true,
                last_sent: None,
                play_counted: false,
                sleep: Sleep::Off,
                sleep_fired: false,
            }),
        }
    }
}

impl PlaybackTracker {
    fn lock(&self) -> MutexGuard<'_, State> {
        self.state.lock().unwrap_or_else(PoisonError::into_inner)
    }

    pub fn listen(&self, listener: impl Fn(PlaybackEventDto) -> bool + Send + 'static) {
        let mut state = self.lock();
        state.listener = Some(Box::new(listener));
        state.last_sent = None;
    }

    pub fn set_visible(&self, visible: bool) {
        let mut state = self.lock();
        if visible && !state.visible {
            // Hiện lại cửa sổ thì báo ngay, không chờ hết nhịp.
            state.last_sent = None;
        }
        state.visible = visible;
    }

    pub fn set_sleep(&self, mode: SleepModeDto, minutes: u32) {
        self.lock().sleep = match mode {
            SleepModeDto::Off => Sleep::Off,
            SleepModeDto::Duration => {
                Sleep::At(Instant::now() + Duration::from_secs(u64::from(minutes) * 60))
            }
            SleepModeDto::EndOfTrack => Sleep::EndOfTrack,
            SleepModeDto::EndOfAlbum => Sleep::EndOfAlbum,
        };
    }

    /// Gọi mỗi khi một bài bắt đầu phát từ đầu.
    pub fn track_started(&self) {
        self.lock().play_counted = false;
    }

    /// Có phải dừng khi bài này kết thúc hay không, thay vì sang bài kế.
    pub fn stops_after(&self, queue_index: usize, queue_len: usize) -> bool {
        match self.lock().sleep {
            Sleep::EndOfTrack => true,
            Sleep::EndOfAlbum => queue_index + 1 >= queue_len,
            Sleep::Off | Sleep::At(_) => false,
        }
    }

    pub fn sleep_time_reached(&self, now: Instant) -> bool {
        matches!(self.lock().sleep, Sleep::At(at) if now >= at)
    }

    /// Đánh dấu đã tắt theo hẹn giờ. Giao diện được báo ở lần `observe` kế tiếp.
    pub fn sleep_done(&self) {
        let mut state = self.lock();
        state.sleep = Sleep::Off;
        state.sleep_fired = true;
    }

    /// Gọi sau mỗi vòng của luồng âm thanh.
    pub fn observe(&self, snapshot: PlaybackSnapshot, track: Option<&TrackItem>, now: Instant) {
        let mut state = self.lock();
        if state.listener.is_none() {
            return;
        }
        let played_track = track
            .filter(|_| !state.play_counted && counts_as_played(&snapshot))
            .map(|track| TrackItem {
                duration_secs: if track.duration_secs == 0 {
                    snapshot.duration_sec
                } else {
                    track.duration_secs
                },
                ..track.clone()
            });
        let sleep_fired = state.sleep_fired;
        let interval = if state.visible {
            VISIBLE_INTERVAL
        } else {
            HIDDEN_INTERVAL
        };
        let due = match &state.last_sent {
            None => true,
            Some((last, at)) => is_due(last, *at, &snapshot, now, interval),
        };
        if !due && played_track.is_none() && !sleep_fired {
            return;
        }

        state.play_counted |= played_track.is_some();
        state.sleep_fired = false;
        state.last_sent = Some((snapshot.clone(), now));
        let delivered = state.listener.as_ref().is_some_and(|listener| {
            listener(PlaybackEventDto {
                snapshot,
                played_track,
                sleep_fired,
            })
        });
        if !delivered {
            state.listener = None;
        }
    }
}

fn counts_as_played(snapshot: &PlaybackSnapshot) -> bool {
    let threshold = match snapshot.duration_sec {
        secs @ 1..=9 => secs as f64 * 0.5,
        _ => PLAYED_AFTER_SECS,
    };
    snapshot.is_playing && snapshot.position_sec >= threshold
}

fn is_due(
    last: &PlaybackSnapshot,
    sent_at: Instant,
    next: &PlaybackSnapshot,
    now: Instant,
    interval: Duration,
) -> bool {
    let since = now.saturating_duration_since(sent_at);
    if (next.is_playing || next.is_loading) && since >= interval {
        return true;
    }
    let expected = if last.is_playing {
        last.position_sec + since.as_secs_f64() * f64::from(last.speed)
    } else {
        last.position_sec
    };
    if (next.position_sec - expected).abs() > POSITION_JUMP_SECS {
        return true;
    }
    // Vị trí và phổ âm đổi liên tục, không tính là thay đổi trạng thái.
    let same_state = PlaybackSnapshot {
        position_sec: last.position_sec,
        spectrum_levels: last.spectrum_levels.clone(),
        ..next.clone()
    } == *last;
    !same_state
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::TrackSource;
    use std::sync::Arc;

    fn track() -> TrackItem {
        TrackItem {
            id: "a".to_string(),
            title: "A".to_string(),
            artist: "Tester".to_string(),
            album: "Test".to_string(),
            duration_secs: 0,
            path_or_url: "a.mp3".to_string(),
            cover_art: None,
            source: TrackSource::Local,
            file_size_bytes: None,
        }
    }

    fn playing(position_sec: f64) -> PlaybackSnapshot {
        PlaybackSnapshot {
            is_playing: true,
            has_track: true,
            track_id: "a".to_string(),
            duration_sec: 200,
            position_sec,
            ..PlaybackSnapshot::default()
        }
    }

    fn listening() -> (PlaybackTracker, Arc<Mutex<Vec<PlaybackEventDto>>>) {
        let tracker = PlaybackTracker::default();
        let events = Arc::new(Mutex::new(Vec::new()));
        let sink = Arc::clone(&events);
        tracker.listen(move |event| {
            sink.lock().unwrap().push(event);
            true
        });
        (tracker, events)
    }

    /// Phát từ `from` giây trong `secs` giây, mỗi vòng 80 ms như luồng âm thanh.
    fn play(tracker: &PlaybackTracker, start: Instant, from: f64, secs: f64) {
        let mut at = 0.0;
        while at < secs {
            tracker.observe(
                playing(from + at),
                Some(&track()),
                start + Duration::from_secs_f64(at),
            );
            at += 0.08;
        }
    }

    #[test]
    fn hidden_window_reports_less_often_but_still_counts_the_play_once() {
        let start = Instant::now();
        let (tracker, events) = listening();
        tracker.set_visible(false);
        play(&tracker, start, 0.0, 10.0);

        let events = events.lock().unwrap();
        assert!((9..=12).contains(&events.len()), "{} events", events.len());
        let played: Vec<_> = events.iter().filter_map(|e| e.played_track.as_ref()).collect();
        assert_eq!(played.len(), 1);
        assert_eq!(played[0].duration_secs, 200);
    }

    #[test]
    fn restarting_a_track_counts_it_again() {
        let start = Instant::now();
        let (tracker, events) = listening();
        play(&tracker, start, 0.0, 6.0);
        tracker.track_started();
        play(&tracker, start + Duration::from_secs(6), 0.0, 6.0);
        let events = events.lock().unwrap();
        assert_eq!(events.iter().filter(|e| e.played_track.is_some()).count(), 2);
    }

    #[test]
    fn paused_player_is_silent_until_something_changes() {
        let now = Instant::now();
        let (tracker, events) = listening();
        let paused = PlaybackSnapshot {
            is_playing: false,
            ..playing(30.0)
        };
        for i in 0..50 {
            tracker.observe(paused.clone(), Some(&track()), now + Duration::from_millis(80 * i));
        }
        assert_eq!(events.lock().unwrap().len(), 1);

        let later = now + Duration::from_secs(60);
        let sought = PlaybackSnapshot {
            position_sec: 90.0,
            ..paused.clone()
        };
        tracker.observe(sought.clone(), Some(&track()), later);
        let quieter = PlaybackSnapshot {
            volume: 0.1,
            ..sought
        };
        tracker.observe(quieter, Some(&track()), later);
        assert_eq!(events.lock().unwrap().len(), 3);
        assert!(events.lock().unwrap().iter().all(|e| e.played_track.is_none()));
    }

    #[test]
    fn sleep_modes_pick_the_right_moment() {
        let tracker = PlaybackTracker::default();
        assert!(!tracker.stops_after(0, 3));

        tracker.set_sleep(SleepModeDto::EndOfTrack, 0);
        assert!(tracker.stops_after(0, 3));

        tracker.set_sleep(SleepModeDto::EndOfAlbum, 0);
        assert!(!tracker.stops_after(1, 3));
        assert!(tracker.stops_after(2, 3));

        tracker.set_sleep(SleepModeDto::Duration, 30);
        assert!(!tracker.stops_after(2, 3));
        assert!(!tracker.sleep_time_reached(Instant::now() + Duration::from_secs(29 * 60)));
        assert!(tracker.sleep_time_reached(Instant::now() + Duration::from_secs(30 * 60)));

        tracker.sleep_done();
        assert!(!tracker.sleep_time_reached(Instant::now() + Duration::from_secs(3600)));
    }

    #[test]
    fn closed_listener_is_dropped() {
        let tracker = PlaybackTracker::default();
        let calls = Arc::new(Mutex::new(0));
        let counter = Arc::clone(&calls);
        tracker.listen(move |_| {
            *counter.lock().unwrap() += 1;
            false
        });
        let now = Instant::now();
        tracker.observe(playing(0.0), Some(&track()), now);
        tracker.observe(playing(9.0), Some(&track()), now + Duration::from_secs(9));
        assert_eq!(*calls.lock().unwrap(), 1);
    }
}
