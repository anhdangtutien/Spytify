//! Helpers that keep the core working inside the iOS app sandbox.
//!
//! * The app container path contains a UUID that can change when the app is
//!   re-signed or reinstalled, so absolute paths saved earlier are rewritten to
//!   the current container once per launch.
//! * iOS stops the audio unit during calls, Siri, alarms, etc. The Swift side
//!   reports those events through the exported C functions below and the audio
//!   thread picks them up on its next tick.
//!
//! The module is compiled on every platform so it can be unit-tested; only the
//! iOS runner calls into it.

use rusqlite::{params, Connection};
use std::path::Path;
use std::sync::atomic::{AtomicU8, Ordering};

const SIGNAL_NONE: u8 = 0;
const SIGNAL_INTERRUPTED: u8 = 1;
const SIGNAL_RESUME: u8 = 2;
const SIGNAL_REBUILD_PAUSED: u8 = 3;

static AUDIO_SIGNAL: AtomicU8 = AtomicU8::new(SIGNAL_NONE);

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AudioSignal {
    Interrupted,
    Ended { should_resume: bool },
}

pub fn take_audio_signal() -> Option<AudioSignal> {
    match AUDIO_SIGNAL.swap(SIGNAL_NONE, Ordering::AcqRel) {
        SIGNAL_INTERRUPTED => Some(AudioSignal::Interrupted),
        SIGNAL_RESUME => Some(AudioSignal::Ended { should_resume: true }),
        SIGNAL_REBUILD_PAUSED => Some(AudioSignal::Ended { should_resume: false }),
        _ => None,
    }
}

/// True when iOS reported an event the audio thread has not handled yet.
pub fn audio_signal_pending() -> bool {
    AUDIO_SIGNAL.load(Ordering::Acquire) != SIGNAL_NONE
}

/// Called from Swift when `AVAudioSession` reports an interruption.
#[no_mangle]
pub extern "C" fn ferrum_ios_audio_interrupted() {
    AUDIO_SIGNAL.store(SIGNAL_INTERRUPTED, Ordering::Release);
}

/// Called from Swift when the interruption ends (or media services restart).
#[no_mangle]
pub extern "C" fn ferrum_ios_audio_interruption_ended(should_resume: bool) {
    let signal = if should_resume {
        SIGNAL_RESUME
    } else {
        SIGNAL_REBUILD_PAUSED
    };
    AUDIO_SIGNAL.store(signal, Ordering::Release);
}

const CONTAINER_MARKER_FILE: &str = "container-home.txt";

/// Rewrites saved absolute paths when the container moved since last launch.
pub fn rebase_container_paths(data_dir: &Path, home: &str) {
    let home = home.trim_end_matches('/');
    if home.is_empty() {
        return;
    }
    let _ = std::fs::create_dir_all(data_dir);
    let marker = data_dir.join(CONTAINER_MARKER_FILE);
    let previous = std::fs::read_to_string(&marker)
        .map(|s| s.trim().to_string())
        .unwrap_or_default();
    if previous == home {
        return;
    }
    if !previous.is_empty() {
        rebase_json_files(data_dir, &previous, home);
        rebase_library_db(&data_dir.join("ferrum_library.db"), &previous, home);
    }
    let _ = std::fs::write(&marker, home);
}

fn replace_home(text: &str, old: &str, new: &str) -> String {
    // Local track ids embed the lower-cased path, so rewrite both spellings.
    text.replace(old, new)
        .replace(&old.to_lowercase(), &new.to_lowercase())
}

fn rebase_json_files(dir: &Path, old: &str, new: &str) {
    let Ok(entries) = std::fs::read_dir(dir) else {
        return;
    };
    for path in entries.flatten().map(|e| e.path()) {
        if path.extension().and_then(|e| e.to_str()) != Some("json") {
            continue;
        }
        let Ok(body) = std::fs::read_to_string(&path) else {
            continue;
        };
        let updated = replace_home(&body, old, new);
        if updated != body {
            let _ = std::fs::write(&path, updated);
        }
    }
}

fn rebase_library_db(path: &Path, old: &str, new: &str) {
    if !path.exists() {
        return;
    }
    let Ok(conn) = Connection::open(path) else {
        return;
    };
    const COLUMNS: [(&str, &str); 13] = [
        ("favorites", "id"),
        ("favorites", "path_or_url"),
        ("favorites", "cover_art"),
        ("history", "track_id"),
        ("history", "path_or_url"),
        ("history", "cover_art"),
        ("plays", "track_id"),
        ("plays", "cover_art"),
        ("albums", "cover_art"),
        ("album_tracks", "track_id"),
        ("album_tracks", "path_or_url"),
        ("album_tracks", "cover_art"),
        ("documents", "body"),
    ];
    for (table, column) in COLUMNS {
        let sql = format!(
            "UPDATE {table} SET {column} = replace(replace({column}, ?1, ?2), ?3, ?4)
             WHERE instr({column}, ?1) > 0 OR instr({column}, ?3) > 0"
        );
        let _ = conn.execute(
            &sql,
            params![old, new, old.to_lowercase(), new.to_lowercase()],
        );
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rebases_json_and_database_after_container_moves() {
        let dir = std::env::temp_dir().join(format!("ferrum_ios_{}", uuid::Uuid::new_v4()));
        let old = "/var/mobile/Containers/Data/Application/AAAA-1111";
        let new = "/var/mobile/Containers/Data/Application/BBBB-2222";
        rebase_container_paths(&dir, old);

        let json = dir.join("offline_downloads.json");
        std::fs::write(&json, format!("[\"{old}/Documents/Spytify/a.mp3\"]")).unwrap();
        let db_path = dir.join("ferrum_library.db");
        {
            let conn = Connection::open(&db_path).unwrap();
            conn.execute_batch(
                "CREATE TABLE favorites (id TEXT PRIMARY KEY, path_or_url TEXT, cover_art TEXT);",
            )
            .unwrap();
            conn.execute(
                "INSERT INTO favorites VALUES (?1, ?2, NULL)",
                params![
                    format!("loc_{}/documents/a.mp3", old.to_lowercase()),
                    format!("{old}/Documents/a.mp3")
                ],
            )
            .unwrap();
        }

        rebase_container_paths(&dir, new);

        let body = std::fs::read_to_string(&json).unwrap();
        assert_eq!(body, format!("[\"{new}/Documents/Spytify/a.mp3\"]"));
        let conn = Connection::open(&db_path).unwrap();
        let (id, path): (String, String) = conn
            .query_row("SELECT id, path_or_url FROM favorites", [], |r| {
                Ok((r.get(0)?, r.get(1)?))
            })
            .unwrap();
        assert_eq!(id, format!("loc_{}/documents/a.mp3", new.to_lowercase()));
        assert_eq!(path, format!("{new}/Documents/a.mp3"));
        drop(conn);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
