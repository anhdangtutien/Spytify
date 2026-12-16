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
    let mut s = artist.trim().to_string();
    for suffix in [" - Topic", " - topic", "VEVO", "Official"] {
        if s.ends_with(suffix) {
            let new_len = s.len().saturating_sub(suffix.len());
            s.truncate(new_len);
        }
    }
    s.trim().to_string()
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

pub async fn fetch_lyrics(
    title: &str,
    artist: &str,
    duration_secs: Option<u64>,
) -> Result<LyricsDataDto, String> {
    let clean_t = clean_track_title(title);
    let clean_a = clean_artist_name(artist);
    if clean_t.is_empty() {
        return Err("Thiếu tên bài hát để tìm lời.".to_string());
    }

    let client = reqwest::Client::builder()
        .user_agent("Spytify-Ferrum/1.5.6")
        .timeout(Duration::from_secs(8))
        .build()
        .map_err(|e| e.to_string())?;

    let mut params = vec![
        ("track_name", clean_t.clone()),
        ("artist_name", clean_a.clone()),
    ];
    if let Some(d) = duration_secs.filter(|&v| v > 0) {
        params.push(("duration", d.to_string()));
    }

    if let Ok(resp) = client
        .get("https://lrclib.net/api/get")
        .query(&params)
        .send()
        .await
    {
        if resp.status().is_success() {
            if let Ok(val) = resp.json::<Value>().await {
                if let Some(parsed) = extract_lrclib_entry(&val) {
                    return Ok(parsed);
                }
            }
        }
    }

    let query = if clean_a.is_empty() {
        clean_t.clone()
    } else {
        format!("{clean_t} {clean_a}")
    };
    let resp = client
        .get("https://lrclib.net/api/search")
        .query(&[("q", query)])
        .send()
        .await
        .map_err(|e| format!("Không thể kết nối LRCLIB: {e}"))?;

    if !resp.status().is_success() {
        return Err(format!("LRCLIB trả về HTTP {}", resp.status()));
    }

    let items: Vec<Value> = resp.json().await.map_err(|e| e.to_string())?;
    for item in &items {
        if let Some(parsed) = extract_lrclib_entry(item) {
            return Ok(parsed);
        }
    }

    Err("Không tìm thấy lời bài hát phù hợp trên LRCLIB.".to_string())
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
