//! Lấy phụ đề của video YouTube để app tự hiện lên hình.

use super::youtube_video::fetch_player;
use crate::i18n::{is_vietnamese, tr};
use serde_json::Value;
use std::time::Duration;

/// YouTube chỉ trả phụ đề khi yêu cầu đến từ đúng trình duyệt đã hỏi video.
const USER_AGENT: &str = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15";

#[derive(Debug, Clone, PartialEq)]
pub struct CaptionCueDto {
    pub start_sec: f64,
    pub end_sec: f64,
    pub text: String,
}

struct Track<'a> {
    url: &'a str,
    language: &'a str,
    auto: bool,
}

fn load_error() -> String {
    tr("Không tải được phụ đề", "Couldn't load the captions").to_string()
}

/// Ưu tiên bản người viết đúng ngôn ngữ của app, rồi bản mặc định của video,
/// cuối cùng mới tới bản YouTube tự nghe ra.
fn pick_track<'a>(player: &'a Value, language: &str) -> Option<Track<'a>> {
    let list = player.pointer("/captions/playerCaptionsTracklistRenderer")?;
    let track = |entry: &'a Value| {
        Some(Track {
            url: entry.get("baseUrl")?.as_str().filter(|url| !url.is_empty())?,
            language: entry.get("languageCode").and_then(Value::as_str).unwrap_or(""),
            auto: entry.get("kind").and_then(Value::as_str) == Some("asr"),
        })
    };
    let entries = list.get("captionTracks")?.as_array()?;
    let default_url = list
        .pointer("/audioTracks/0/defaultCaptionTrackIndex")
        .and_then(Value::as_u64)
        .and_then(|index| entries.get(index as usize))
        .and_then(track)
        .map(|t| t.url);
    entries.iter().filter_map(track).min_by_key(|t| {
        let same_language = t.language.split('-').next() == Some(language);
        (t.auto, !same_language, Some(t.url) != default_url)
    })
}

fn parse_cues(body: &Value, auto: bool) -> Option<Vec<CaptionCueDto>> {
    let mut cues: Vec<CaptionCueDto> = body
        .get("events")?
        .as_array()?
        .iter()
        .filter_map(|event| {
            let text: String = event
                .get("segs")?
                .as_array()?
                .iter()
                .filter_map(|seg| seg.get("utf8")?.as_str())
                .collect();
            let text = text.trim();
            let start = event.get("tStartMs")?.as_f64()? / 1000.0;
            let length = event.get("dDurationMs").and_then(Value::as_f64)? / 1000.0;
            (!text.is_empty() && length > 0.0).then(|| CaptionCueDto {
                start_sec: start,
                end_sec: start + length,
                text: text.to_string(),
            })
        })
        .collect();
    // Bản tự động kéo dài câu cũ đè lên câu mới, nên cắt câu cũ khi câu mới bắt đầu.
    if auto {
        for i in 1..cues.len() {
            let next = cues[i].start_sec;
            cues[i - 1].end_sec = cues[i - 1].end_sec.min(next);
        }
    }
    Some(cues)
}

/// Các câu phụ đề của video. Danh sách rỗng nghĩa là video không có phụ đề.
pub async fn load_captions(video_id: &str) -> Result<Vec<CaptionCueDto>, String> {
    let player = fetch_player(video_id).await?;
    let language = if is_vietnamese() { "vi" } else { "en" };
    let Some(track) = pick_track(&player, language) else {
        return Ok(Vec::new());
    };
    let mut url = reqwest::Url::parse(track.url).map_err(|_| load_error())?;
    url.query_pairs_mut().append_pair("fmt", "json3");
    let body = reqwest::Client::builder()
        .timeout(Duration::from_secs(8))
        .user_agent(USER_AGENT)
        .build()
        .map_err(|_| load_error())?
        .get(url)
        .send()
        .await
        .and_then(|res| res.error_for_status())
        .map_err(|_| load_error())?
        .json::<Value>()
        .await
        .map_err(|_| load_error())?;
    parse_cues(&body, track.auto).ok_or_else(load_error)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn player(tracks: Value, default: u64) -> Value {
        json!({ "captions": { "playerCaptionsTracklistRenderer": {
            "captionTracks": tracks,
            "audioTracks": [{ "defaultCaptionTrackIndex": default }]
        } } })
    }

    #[test]
    fn written_captions_in_the_app_language_come_first() {
        let p = player(
            json!([
                { "baseUrl": "auto-vi", "languageCode": "vi", "kind": "asr" },
                { "baseUrl": "en", "languageCode": "en" },
                { "baseUrl": "ja", "languageCode": "ja" },
                { "baseUrl": "vi", "languageCode": "vi-VN" },
            ]),
            2,
        );
        assert_eq!(pick_track(&p, "vi").unwrap().url, "vi");
        assert_eq!(pick_track(&p, "en").unwrap().url, "en");
        assert_eq!(pick_track(&p, "ko").unwrap().url, "ja");
    }

    #[test]
    fn automatic_captions_are_the_last_choice_and_none_is_possible() {
        let auto = player(
            json!([{ "baseUrl": "auto", "languageCode": "ja", "kind": "asr" }]),
            0,
        );
        assert!(pick_track(&auto, "vi").unwrap().auto);
        assert!(pick_track(&json!({}), "vi").is_none());
        assert!(pick_track(&player(json!([]), 0), "vi").is_none());
    }

    #[test]
    fn automatic_lines_stop_when_the_next_one_starts() {
        let body = json!({ "events": [
            { "tStartMs": 0, "dDurationMs": 211879, "id": 1 },
            { "tStartMs": 320, "dDurationMs": 20000, "segs": [{ "utf8": "[Music]" }] },
            { "tStartMs": 18790, "aAppend": 1, "segs": [{ "utf8": "\n" }] },
            { "tStartMs": 18800, "dDurationMs": 7160,
              "segs": [{ "utf8": "We're" }, { "utf8": " no" }] },
        ] });
        let cues = parse_cues(&body, true).unwrap();
        assert_eq!(cues.len(), 2);
        assert_eq!(cues[0].end_sec, 18.8);
        assert_eq!(cues[1].text, "We're no");
        assert_eq!(parse_cues(&body, false).unwrap()[0].end_sec, 20.32);
        assert_eq!(parse_cues(&json!({}), false), None);
    }

    #[tokio::test]
    #[ignore = "cần mạng YouTube"]
    async fn live_captions_have_lines() {
        assert!(load_captions("dQw4w9WgXcQ").await.unwrap().len() > 20);
    }
}
