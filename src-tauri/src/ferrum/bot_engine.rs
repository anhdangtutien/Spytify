use crate::sources::youtube::{
    check_youtube_embeddable, extract_youtube_url_id, search_youtube,
};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::sync::Mutex;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct BotRequestedBy {
    pub id: String,
    pub name: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct BotTrack {
    pub id: String,
    pub title: String,
    pub artist: String,
    pub url_or_id: String,
    pub requested_by: Option<BotRequestedBy>,
    pub thumbnail: Option<String>,
    pub duration_secs: Option<u64>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct ResolvedBotTrack {
    pub video_id: String,
    pub title: String,
    pub artist: String,
    pub thumbnail: Option<String>,
    pub duration_secs: Option<u64>,
    pub embeddable: bool,
    pub replaced_blocked: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default, PartialEq, Eq)]
pub struct BotQueueSnapshot {
    pub current_track: Option<BotTrack>,
    pub queue: Vec<BotTrack>,
    pub is_playing: bool,
    pub is_looping: bool,
    pub voice_channel_id: Option<String>,
    pub started_at: Option<u64>,
}

pub struct FerrumBotEngine {
    states: Mutex<HashMap<String, BotQueueSnapshot>>,
}

impl FerrumBotEngine {
    pub fn new() -> Self {
        Self {
            states: Mutex::new(HashMap::new()),
        }
    }

    fn key(server_id: &str, bot_id: &str) -> String {
        let clean_bot = if bot_id.trim().is_empty() {
            "usr_music_bot"
        } else {
            bot_id.trim()
        };
        format!("{}::{}", server_id.trim(), clean_bot)
    }

    pub fn get_state(&self, server_id: &str, bot_id: &str) -> Result<BotQueueSnapshot, String> {
        let guard = self.states.lock().map_err(|e| e.to_string())?;
        Ok(guard
            .get(&Self::key(server_id, bot_id))
            .cloned()
            .unwrap_or_default())
    }

    pub fn sync_state(
        &self,
        server_id: &str,
        bot_id: &str,
        snapshot: BotQueueSnapshot,
    ) -> Result<BotQueueSnapshot, String> {
        let mut guard = self.states.lock().map_err(|e| e.to_string())?;
        guard.insert(Self::key(server_id, bot_id), snapshot.clone());
        Ok(snapshot)
    }

    pub fn enqueue(
        &self,
        server_id: &str,
        bot_id: &str,
        track: BotTrack,
        voice_channel_id: Option<String>,
        now_ms: u64,
    ) -> Result<BotQueueSnapshot, String> {
        let mut guard = self.states.lock().map_err(|e| e.to_string())?;
        let k = Self::key(server_id, bot_id);
        let entry = guard.entry(k).or_default();
        if let Some(ch) = voice_channel_id {
            entry.voice_channel_id = Some(ch);
        }
        if entry.current_track.is_none() || !entry.is_playing {
            entry.current_track = Some(track);
            entry.is_playing = true;
            entry.started_at = Some(now_ms);
        } else {
            entry.queue.push(track);
        }
        Ok(entry.clone())
    }

    pub fn advance_next(
        &self,
        server_id: &str,
        bot_id: &str,
        ended_track_id: Option<&str>,
        now_ms: u64,
    ) -> Result<BotQueueSnapshot, String> {
        let mut guard = self.states.lock().map_err(|e| e.to_string())?;
        let k = Self::key(server_id, bot_id);
        let entry = guard.entry(k).or_default();

        let Some(ref cur) = entry.current_track else {
            return Ok(entry.clone());
        };
        if let Some(ended_id) = ended_track_id {
            if !ended_id.is_empty() && cur.id != ended_id {
                return Ok(entry.clone());
            }
        }
        // Bảo vệ chống sự kiện ended giả mạo từ YouTube iframe (< 4s sau khi bắt đầu phát)
        if let Some(started) = entry.started_at {
            if now_ms.saturating_sub(started) < 4000 {
                return Ok(entry.clone());
            }
        }

        if entry.is_looping {
            entry.is_playing = true;
            entry.started_at = Some(now_ms);
            return Ok(entry.clone());
        }

        if !entry.queue.is_empty() {
            let next = entry.queue.remove(0);
            entry.current_track = Some(next);
            entry.is_playing = true;
            entry.started_at = Some(now_ms);
        } else {
            entry.current_track = None;
            entry.is_playing = false;
            entry.started_at = None;
        }
        Ok(entry.clone())
    }

    pub fn skip(
        &self,
        server_id: &str,
        bot_id: &str,
        now_ms: u64,
    ) -> Result<BotQueueSnapshot, String> {
        let mut guard = self.states.lock().map_err(|e| e.to_string())?;
        let k = Self::key(server_id, bot_id);
        let entry = guard.entry(k).or_default();
        if !entry.queue.is_empty() {
            let next = entry.queue.remove(0);
            entry.current_track = Some(next);
            entry.is_playing = true;
            entry.started_at = Some(now_ms);
        } else {
            entry.current_track = None;
            entry.is_playing = false;
            entry.started_at = None;
        }
        Ok(entry.clone())
    }

    pub fn set_loop(
        &self,
        server_id: &str,
        bot_id: &str,
        looping: bool,
    ) -> Result<BotQueueSnapshot, String> {
        let mut guard = self.states.lock().map_err(|e| e.to_string())?;
        let entry = guard.entry(Self::key(server_id, bot_id)).or_default();
        entry.is_looping = looping;
        Ok(entry.clone())
    }

    pub fn clear(&self, server_id: &str, bot_id: &str) -> Result<BotQueueSnapshot, String> {
        let mut guard = self.states.lock().map_err(|e| e.to_string())?;
        let entry = guard.entry(Self::key(server_id, bot_id)).or_default();
        entry.current_track = None;
        entry.queue.clear();
        entry.is_playing = false;
        entry.is_looping = false;
        entry.started_at = None;
        Ok(entry.clone())
    }
}

async fn fetch_youtube_oembed(video_id: &str) -> Option<(String, String, Option<String>)> {
    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(4))
        .build()
        .ok()?;
    let urls = [
        format!("https://www.youtube.com/oembed?url=https://www.youtube.com/watch?v={video_id}&format=json"),
        format!("https://noembed.com/embed?url=https://www.youtube.com/watch?v={video_id}"),
    ];
    for url in urls {
        if let Ok(resp) = client.get(&url).send().await {
            if resp.status().is_success() {
                if let Ok(val) = resp.json::<serde_json::Value>().await {
                    if let Some(title) = val.get("title").and_then(|v| v.as_str()) {
                        let clean_title = title.trim();
                        if !clean_title.is_empty() {
                            let author = val
                                .get("author_name")
                                .and_then(|v| v.as_str())
                                .unwrap_or("YouTube")
                                .trim()
                                .to_string();
                            let thumb = val
                                .get("thumbnail_url")
                                .and_then(|v| v.as_str())
                                .map(|s| s.to_string());
                            return Some((clean_title.to_string(), author, thumb));
                        }
                    }
                }
            }
        }
    }
    None
}

async fn pick_embeddable_candidate(
    query: &str,
) -> Result<Option<ResolvedBotTrack>, String> {
    let candidates = search_youtube(query).await?;
    let mut first_valid: Option<ResolvedBotTrack> = None;
    let mut probed = 0usize;

    for cand in candidates {
        let raw_id = cand.url_or_id.trim();
        let clean_id = extract_youtube_url_id(raw_id)
            .unwrap_or_else(|| raw_id.trim_start_matches("yt_").to_string());
        if clean_id.len() != 11
            || !clean_id
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
        {
            continue;
        }
        let item = ResolvedBotTrack {
            video_id: clean_id.clone(),
            title: if cand.title.trim().is_empty() {
                query.trim().to_string()
            } else {
                cand.title
            },
            artist: if cand.artist.trim().is_empty() {
                "YouTube".to_string()
            } else {
                cand.artist
            },
            thumbnail: cand.thumbnail,
            duration_secs: Some(cand.duration_secs),
            embeddable: false,
            replaced_blocked: false,
        };
        if first_valid.is_none() {
            first_valid = Some(item.clone());
        }
        if probed < 4 {
            probed += 1;
            if matches!(check_youtube_embeddable(&clean_id).await, Ok(true)) {
                return Ok(Some(ResolvedBotTrack {
                    embeddable: true,
                    replaced_blocked: probed > 1,
                    ..item
                }));
            }
        } else {
            break;
        }
    }

    Ok(first_valid)
}

/// Resolves a `/play` query or YouTube URL in Rust, verifying Innertube embeddability and
/// choosing an unblocked fallback candidate automatically if the primary video cannot embed.
pub async fn resolve_play_query(query: &str) -> Result<ResolvedBotTrack, String> {
    let trimmed = query.trim();
    if trimmed.is_empty() {
        return Err("Query cannot be empty".to_string());
    }

    if let Some(direct_id) = extract_youtube_url_id(trimmed) {
        let (oembed_res, embed_ok) = tokio::join!(
            fetch_youtube_oembed(&direct_id),
            check_youtube_embeddable(&direct_id)
        );
        let (title, artist, thumb) = oembed_res.unwrap_or_else(|| {
            (
                trimmed.to_string(),
                "YouTube".to_string(),
                Some(format!("https://i.ytimg.com/vi/{direct_id}/hqdefault.jpg")),
            )
        });
        let is_embeddable = matches!(embed_ok, Ok(true));

        if !is_embeddable && title != trimmed {
            if let Ok(Some(alt)) = pick_embeddable_candidate(&format!("{title} {artist}")).await {
                if alt.embeddable {
                    return Ok(ResolvedBotTrack {
                        video_id: alt.video_id,
                        title,
                        artist,
                        thumbnail: alt.thumbnail.or(thumb),
                        duration_secs: alt.duration_secs,
                        embeddable: true,
                        replaced_blocked: true,
                    });
                }
            }
        }

        return Ok(ResolvedBotTrack {
            video_id: direct_id,
            title,
            artist,
            thumbnail: thumb,
            duration_secs: None,
            embeddable: is_embeddable,
            replaced_blocked: false,
        });
    }

    pick_embeddable_candidate(trimmed)
        .await?
        .ok_or_else(|| format!("No valid YouTube track found for \"{trimmed}\""))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_track(id: &str, vid: &str) -> BotTrack {
        BotTrack {
            id: id.to_string(),
            title: format!("Track {id}"),
            artist: "Ferrum Artist".to_string(),
            url_or_id: vid.to_string(),
            requested_by: Some(BotRequestedBy {
                id: "usr_1".to_string(),
                name: "Pilot".to_string(),
            }),
            thumbnail: None,
            duration_secs: Some(180),
        }
    }

    #[test]
    fn enqueue_advance_loop_skip_and_clear_work() {
        let engine = FerrumBotEngine::new();
        let s1 = engine
            .enqueue("srv_1", "usr_music_bot", sample_track("t1", "dQw4w9WgXcQ"), Some("ch_v".into()), 10_000)
            .unwrap();
        assert!(s1.is_playing);
        assert_eq!(s1.current_track.as_ref().unwrap().id, "t1");
        assert!(s1.queue.is_empty());

        let s2 = engine
            .enqueue("srv_1", "usr_music_bot", sample_track("t2", "sVx1mJDeUj8"), None, 11_000)
            .unwrap();
        assert_eq!(s2.queue.len(), 1);

        // Guard: advancing within < 4 seconds of start does NOT advance track
        let guarded = engine.advance_next("srv_1", "usr_music_bot", Some("t1"), 12_500).unwrap();
        assert_eq!(guarded.current_track.as_ref().unwrap().id, "t1");
        assert_eq!(guarded.queue.len(), 1);

        // Looping keeps t1 active after > 4s
        engine.set_loop("srv_1", "usr_music_bot", true).unwrap();
        let looped = engine.advance_next("srv_1", "usr_music_bot", Some("t1"), 15_000).unwrap();
        assert_eq!(looped.current_track.as_ref().unwrap().id, "t1");
        assert_eq!(looped.started_at, Some(15_000));

        // Disable loop and advance -> promotes t2
        engine.set_loop("srv_1", "usr_music_bot", false).unwrap();
        let next = engine.advance_next("srv_1", "usr_music_bot", Some("t1"), 20_000).unwrap();
        assert_eq!(next.current_track.as_ref().unwrap().id, "t2");
        assert!(next.queue.is_empty());

        // Skip when queue empty clears playback
        let after_skip = engine.skip("srv_1", "usr_music_bot", 21_000).unwrap();
        assert!(after_skip.current_track.is_none());
        assert!(!after_skip.is_playing);

        // Clear resets loop & queue
        engine.enqueue("srv_1", "usr_music_bot", sample_track("t3", "8GW6sLrK40k"), None, 22_000).unwrap();
        engine.set_loop("srv_1", "usr_music_bot", true).unwrap();
        let cleared = engine.clear("srv_1", "usr_music_bot").unwrap();
        assert!(cleared.current_track.is_none());
        assert!(cleared.queue.is_empty());
        assert!(!cleared.is_looping);
        assert!(!cleared.is_playing);
    }

    #[test]
    fn sync_state_replaces_snapshot() {
        let engine = FerrumBotEngine::new();
        let snap = BotQueueSnapshot {
            current_track: Some(sample_track("sync_1", "dQw4w9WgXcQ")),
            queue: vec![sample_track("sync_2", "sVx1mJDeUj8")],
            is_playing: true,
            is_looping: true,
            voice_channel_id: Some("vc_1".into()),
            started_at: Some(99_000),
        };
        engine.sync_state("srv_2", "usr_bot_2", snap.clone()).unwrap();
        assert_eq!(engine.get_state("srv_2", "usr_bot_2").unwrap(), snap);
    }
}
