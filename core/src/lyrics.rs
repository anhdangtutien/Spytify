use crate::i18n::tr;
use crate::tr_format;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::time::Duration;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LyricLineDto {
    pub time_secs: f64,
    pub text: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LyricsDataDto {
    pub synced: bool,
    pub lines: Vec<LyricLineDto>,
    pub plain_text: String,
    pub source: String,
}

pub fn clean_track_title(title: &str) -> String {
    let mut s = title.trim().to_string();
    for marker in [
        "[official video]",
        "[official audio]",
        "[official music video]",
        "[official mv]",
        "[mv]",
        "[hd]",
        "[4k]",
        "[audio]",
        "[lyrics]",
        "[lyric]",
        "(official video)",
        "(official audio)",
        "(official music video)",
        "(official mv)",
        "(mv)",
        "(hd)",
        "(4k)",
        "(audio)",
        "(lyrics)",
        "(lyric)",
        "(remastered)",
        "(explicit)",
    ] {
        if let Some(pos) = s.to_ascii_lowercase().find(marker) {
            s.replace_range(pos..pos + marker.len(), "");
        }
    }
    if let Some((before, _)) = s.split_once('|') {
        s = before.to_string();
    }
    for feat in [" ft.", " feat.", " ft ", " feat "] {
        if let Some(pos) = s.to_ascii_lowercase().find(feat) {
            s.truncate(pos);
        }
    }
    s.split_whitespace().collect::<Vec<_>>().join(" ")
}

pub fn clean_artist_name(artist: &str) -> String {
    let mut s = artist.trim();
    for suffix in [" - Topic", " - topic", "VEVO", "Vevo", " Official"] {
        s = s.strip_suffix(suffix).unwrap_or(s).trim_end();
    }
    s.strip_prefix("Official ").unwrap_or(s).trim().to_string()
}

pub fn parse_lrc(lrc: &str) -> Vec<LyricLineDto> {
    let mut lines = Vec::new();
    for raw_line in lrc.lines() {
        let trimmed = raw_line.trim();
        let Some(rest) = trimmed.strip_prefix('[') else {
            continue;
        };
        let Some((tag, lyric)) = rest.split_once(']') else {
            continue;
        };
        let Some((mins_str, secs_str)) = tag.split_once(':') else {
            continue;
        };
        let Ok(mins) = mins_str.trim().parse::<u64>() else {
            continue;
        };
        let Ok(secs) = secs_str.trim().parse::<f64>() else {
            continue;
        };
        let text = lyric.trim();
        if text.is_empty() {
            continue;
        }
        lines.push(LyricLineDto {
            time_secs: (mins as f64) * 60.0 + secs,
            text: text.to_string(),
        });
    }
    lines.sort_by(|a, b| a.time_secs.total_cmp(&b.time_secs));
    lines
}

/// Thông báo khi kho lời trả lời được nhưng không có bài này. Lỗi khác là lỗi mạng.
fn not_found() -> String {
    tr("Không tìm thấy lời bài hát phù hợp trên LRCLIB.", "No lyrics found for this song on LRCLIB.").to_string()
}

/// Bỏ các ngoặc chỉ mô tả bản ghi, ví dụ "(Live)" hoặc "[Official Video HD]".
fn strip_version_brackets(title: &str) -> String {
    const NOISE: [&str; 18] = [
        "official", "live", "video", "audio", "lyric", "visualizer", "remaster", "explicit",
        "prod", "cover", "acoustic", "session", "sped up", "slowed", "nightcore", "karaoke", "4k", "hd",
    ];
    let mut out = String::with_capacity(title.len());
    let mut rest = title;
    while let Some(start) = rest.find(['(', '[']) {
        let close = if rest[start..].starts_with('(') { ')' } else { ']' };
        let Some(len) = rest[start..].find(close) else {
            break;
        };
        let end = start + len + close.len_utf8();
        let inner = rest[start..end].to_lowercase();
        out.push_str(&rest[..start]);
        if !NOISE.iter().any(|word| inner.contains(word)) {
            out.push_str(&rest[start..end]);
        }
        rest = &rest[end..];
    }
    out.push_str(rest);
    out.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// Chỉ giữ chữ và số viết thường để so tên không phụ thuộc dấu câu.
pub(crate) fn compare_key(text: &str) -> String {
    text.to_lowercase()
        .chars()
        .filter(|c| c.is_alphanumeric())
        .collect()
}

/// Các cặp (tên bài, nghệ sĩ) nên thử, từ chắc nhất tới ít chắc hơn.
pub(crate) fn lyric_queries(title: &str, artist: &str) -> Vec<(String, String)> {
    let title = strip_version_brackets(&clean_track_title(title));
    let artist = clean_artist_name(artist);
    let mut out: Vec<(String, String)> = Vec::new();
    let mut push = |t: &str, a: &str| {
        let pair = (t.trim().to_string(), a.trim().to_string());
        if !pair.0.is_empty() && !out.contains(&pair) {
            out.push(pair);
        }
    };
    let split = [" - ", " – ", " — "]
        .iter()
        .find_map(|sep| title.split_once(sep));
    if let Some((left, right)) = split {
        // Tên trên YouTube thường là "Nghệ sĩ - Tên bài", đôi khi ngược lại.
        let artist_key = compare_key(&artist);
        if !artist_key.is_empty() && compare_key(right) == artist_key {
            push(left, right);
        } else {
            push(right, left);
            push(left, right);
        }
    }
    push(&title, &artist);
    out
}

/// Điểm khớp của một kết quả, càng nhỏ càng tốt. `None` nếu là bài khác.
fn score_entry(entry: &Value, title: &str, artist: &str, duration: Option<u64>) -> Option<u64> {
    let text = |key: &str| compare_key(entry.get(key).and_then(Value::as_str).unwrap_or(""));
    let (want_title, want_artist) = (compare_key(title), compare_key(artist));
    let found_title = compare_key(&strip_version_brackets(
        entry.get("trackName").and_then(Value::as_str).unwrap_or(""),
    ));
    let found_artist = text("artistName");
    let related = |a: &str, b: &str| !a.is_empty() && !b.is_empty() && (a.contains(b) || b.contains(a));
    if !related(&found_title, &want_title) {
        return None;
    }
    if !want_artist.is_empty() && !related(&found_artist, &want_artist) {
        return None;
    }
    let synced = entry
        .get("syncedLyrics")
        .and_then(Value::as_str)
        .is_some_and(|raw| !raw.trim().is_empty());
    let gap = match (duration, entry.get("duration").and_then(Value::as_f64)) {
        (Some(want), Some(found)) => (found - want as f64).abs().round() as u64,
        _ => 0,
    };
    Some(
        gap.min(600)
            + if synced { 0 } else { 10_000 }
            + if found_title == want_title { 0 } else { 1_000 },
    )
}

pub async fn fetch_lyrics(
    title: &str,
    artist: &str,
    duration_secs: Option<u64>,
) -> Result<LyricsDataDto, String> {
    let queries = lyric_queries(title, artist);
    if queries.is_empty() {
        return Err(tr("Thiếu tên bài hát để tìm lời.", "The song needs a title to find lyrics.").to_string());
    }
    let duration = duration_secs.filter(|&v| v > 0);
    let client = reqwest::Client::builder()
        .user_agent("Spytify-Ferrum/1.5.6")
        .timeout(Duration::from_secs(8))
        .build()
        .map_err(|e| e.to_string())?;

    let search = |params: Vec<(&'static str, String)>| {
        let request = client.get("https://lrclib.net/api/search").query(&params);
        async move {
            let resp = request
                .send()
                .await
                .map_err(|e| tr_format!("Không thể kết nối LRCLIB: {e}", "Couldn't reach LRCLIB: {e}"))?;
            if !resp.status().is_success() {
                return Err(tr_format!("LRCLIB trả về HTTP {}", "LRCLIB returned HTTP {}", resp.status()));
            }
            resp.json::<Vec<Value>>().await.map_err(|e| e.to_string())
        }
    };

    let mut plain: Option<LyricsDataDto> = None;
    let mut network_error: Option<String> = None;
    for (track, performer) in &queries {
        let mut attempts = Vec::new();
        if !performer.is_empty() {
            attempts.push(vec![
                ("track_name", track.clone()),
                ("artist_name", performer.clone()),
            ]);
        }
        attempts.push(vec![("q", format!("{track} {performer}").trim().to_string())]);
        for params in attempts {
            let items = match search(params).await {
                Ok(items) => items,
                Err(err) => {
                    network_error = Some(err);
                    continue;
                }
            };
            let best = items
                .iter()
                .filter_map(|item| Some((score_entry(item, track, performer, duration)?, item)))
                .min_by_key(|(score, _)| *score)
                .and_then(|(_, item)| extract_lrclib_entry(item));
            match best {
                Some(found) if found.synced => return Ok(found),
                Some(found) => plain = plain.or(Some(found)),
                None => {}
            }
        }
    }

    plain.ok_or_else(|| network_error.unwrap_or_else(|| not_found()))
}

fn extract_lrclib_entry(val: &Value) -> Option<LyricsDataDto> {
    let synced_raw = val
        .get("syncedLyrics")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .trim();
    let plain_raw = val
        .get("plainLyrics")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .trim();

    if !synced_raw.is_empty() {
        let lines = parse_lrc(synced_raw);
        if !lines.is_empty() {
            return Some(LyricsDataDto {
                synced: true,
                lines,
                plain_text: if plain_raw.is_empty() {
                    synced_raw.to_string()
                } else {
                    plain_raw.to_string()
                },
                source: "LRCLIB Synced".to_string(),
            });
        }
    }

    if !plain_raw.is_empty() {
        return Some(LyricsDataDto {
            synced: false,
            lines: Vec::new(),
            plain_text: plain_raw.to_string(),
            source: "LRCLIB Plain".to_string(),
        });
    }

    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cleans_messy_youtube_titles() {
        assert_eq!(
            clean_track_title("Nightcall (Official Audio) ft. Someone | Synthwave"),
            "Nightcall"
        );
        assert_eq!(
            clean_track_title("Sơn Tùng M-TP - Lạc Trôi [Official MV]"),
            "Sơn Tùng M-TP - Lạc Trôi"
        );
        assert_eq!(clean_artist_name("Kavinsky - Topic"), "Kavinsky");
    }

    #[test]
    fn builds_queries_from_youtube_names() {
        let queries = lyric_queries(
            "Arctic Monkeys - Do I Wanna Know? (Live)",
            "Official Arctic Monkeys",
        );
        assert_eq!(
            queries[0],
            ("Do I Wanna Know?".to_string(), "Arctic Monkeys".to_string())
        );
        assert_eq!(
            lyric_queries("Lạc Trôi - Sơn Tùng M-TP", "Sơn Tùng M-TP")[0],
            ("Lạc Trôi".to_string(), "Sơn Tùng M-TP".to_string())
        );
        assert_eq!(
            strip_version_brackets("Creep (Acoustic) (I Wish)"),
            "Creep (I Wish)"
        );
    }

    #[test]
    fn scores_prefer_synced_then_duration_and_reject_other_songs() {
        let entry = |name: &str, artist: &str, dur: f64, synced: &str| {
            serde_json::json!({
                "trackName": name, "artistName": artist, "duration": dur, "syncedLyrics": synced
            })
        };
        let score = |e: &Value| score_entry(e, "Do I Wanna Know?", "Arctic Monkeys", Some(263));
        let near = score(&entry("Do I Wanna Know?", "Arctic Monkeys", 266.0, "[00:01.00] a"));
        let far = score(&entry("Do I Wanna Know?", "Arctic Monkeys", 300.0, "[00:01.00] a"));
        let plain = score(&entry("Do I Wanna Know?", "Arctic Monkeys", 263.0, ""));
        assert!(near < far && far < plain);
        assert_eq!(score(&entry("R U Mine?", "Arctic Monkeys", 263.0, "x")), None);
        assert_eq!(score(&entry("Do I Wanna Know?", "Hozier", 263.0, "x")), None);
    }

    #[tokio::test]
    #[ignore = "cần mạng"]
    async fn live_lrclib_finds_messy_youtube_titles() {
        for (title, artist, secs) in [
            ("Arctic Monkeys - Do I Wanna Know? (Live)", "Official Arctic Monkeys", 263),
            ("ROSÉ & Bruno Mars - APT. (Official Music Video)", "ROSÉ", 173),
            ("SƠN TÙNG M-TP | LẠC TRÔI | OFFICIAL MUSIC VIDEO", "Sơn Tùng M-TP Official", 276),
            ("Suki Waterhouse - Good Looking (Official Video)", "Suki Waterhouse", 212),
            ("HIEUTHUHAI - Nước Ngoài (prod. by Kewtiie)", "HIEUTHUHAI", 186),
        ] {
            match fetch_lyrics(title, artist, Some(secs)).await {
                Ok(l) => println!("OK {title}: synced={} dòng={}", l.synced, l.lines.len()),
                Err(e) => println!("LỖI {title}: {e}"),
            }
        }
    }

    #[test]
    fn parses_and_sorts_lrc_timestamps() {
        let raw = "[00:20.50] Line two\n[00:05.00] Line one\n[invalid] ignore\n[00:10.00]   ";
        let parsed = parse_lrc(raw);
        assert_eq!(parsed.len(), 2);
        assert!((parsed[0].time_secs - 5.0).abs() < 0.01);
        assert_eq!(parsed[0].text, "Line one");
        assert!((parsed[1].time_secs - 20.5).abs() < 0.01);
        assert_eq!(parsed[1].text, "Line two");
    }
}
