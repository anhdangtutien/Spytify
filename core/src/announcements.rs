//! Thông báo gửi từ Spytify Admin, hiện thành thẻ trong app.
//!
//! Cấu hình từ xa có hai chỗ: `broadcast` là tin gửi ngay (bản 1.x cũng đọc),
//! `scheduledBroadcasts` là các tin hẹn giờ. App tự so giờ và phiên bản.

use crate::updater::compare_semver;
use serde::Deserialize;
use serde_json::{json, Value};

const STORE_NAME: &str = "announcements";
const MAX_SCHEDULED: usize = 20;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Entry {
    id: String,
    #[serde(default)]
    title: String,
    #[serde(default)]
    content: String,
    #[serde(rename = "type", default)]
    kind: String,
    action_url: Option<String>,
    min_version: Option<String>,
    max_version: Option<String>,
    #[serde(default)]
    active: bool,
    starts_at: Option<i64>,
    ends_at: Option<i64>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct AnnouncementDto {
    /// Mã của lần gửi, app nhớ mã này khi người dùng đóng thẻ.
    pub id: String,
    pub title: String,
    pub content: String,
    /// `info`, `update`, `warning` hoặc `alert`.
    pub kind: String,
    /// Chỉ có khi link thuộc Spytify.
    pub action_url: Option<String>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct AnnouncementPlanDto {
    pub showing: Vec<AnnouncementDto>,
    /// Số mili giây tới lần mở hoặc đóng kế tiếp.
    pub next_change_ms: Option<i64>,
}

/// Link lạ thì bỏ nút, nội dung vẫn hiện.
fn trusted_link(raw: &str) -> Option<String> {
    let url = reqwest::Url::parse(raw.trim()).ok()?;
    let plain = url.scheme() == "https"
        && url.username().is_empty()
        && url.password().is_none()
        && url.port().is_none();
    let ours = match url.host_str()? {
        "spytify.stream" | "www.spytify.stream" => true,
        "github.com" => url.path().starts_with("/anhdangtutien/"),
        _ => false,
    };
    (plain && ours).then(|| url.to_string())
}

impl Entry {
    fn fits(&self, version: &str) -> bool {
        let limit = |v: &Option<String>| v.clone().filter(|v| !v.trim().is_empty());
        limit(&self.min_version).is_none_or(|min| compare_semver(version, &min).is_ge())
            && limit(&self.max_version).is_none_or(|max| compare_semver(version, &max).is_le())
    }

    fn into_dto(self) -> AnnouncementDto {
        AnnouncementDto {
            action_url: self.action_url.as_deref().and_then(trusted_link),
            kind: match self.kind.as_str() {
                "update" | "warning" | "alert" => self.kind,
                _ => "info".to_string(),
            },
            id: self.id,
            title: self.title.trim().to_string(),
            content: self.content.trim().to_string(),
        }
    }
}

fn plan_at(saved: &Value, version: &str, now: i64) -> AnnouncementPlanDto {
    let usable = |raw: &Value| {
        Entry::deserialize(raw).ok().filter(|e| {
            let blank = e.title.trim().is_empty() && e.content.trim().is_empty();
            !e.id.is_empty() && !blank && e.fits(version)
        })
    };
    let mut next: Option<i64> = None;
    let mut showing: Vec<Entry> = usable(&saved["broadcast"])
        .filter(|e| e.active)
        .into_iter()
        .collect();
    let scheduled = saved["scheduledBroadcasts"].as_array();
    for entry in scheduled.into_iter().flatten().take(MAX_SCHEDULED).filter_map(usable) {
        let (Some(start), Some(end)) = (entry.starts_at, entry.ends_at) else {
            continue;
        };
        if start >= end {
            continue;
        }
        let edge = [start, end].into_iter().find(|&at| at > now);
        next = next.into_iter().chain(edge).min();
        if (start..end).contains(&now) {
            showing.push(entry);
        }
    }
    AnnouncementPlanDto {
        showing: showing.into_iter().map(Entry::into_dto).collect(),
        next_change_ms: next.map(|at| at - now),
    }
}

/// Thông báo đang trong giờ và hợp với bản app này, theo dữ liệu đã lưu.
pub fn current_plan() -> AnnouncementPlanDto {
    let saved = crate::local_store::load(STORE_NAME)
        .ok()
        .flatten()
        .and_then(|text| serde_json::from_str(&text).ok())
        .unwrap_or(Value::Null);
    plan_at(&saved, env!("CARGO_PKG_VERSION"), crate::theme_schedule::now_ms())
}

/// Lưu phần thông báo của cấu hình từ xa vừa tải.
pub(crate) fn save(config: &Value) -> Result<(), String> {
    let saved = json!({
        "broadcast": config["broadcast"],
        "scheduledBroadcasts": config["scheduledBroadcasts"],
    });
    crate::local_store::save(STORE_NAME, &saved.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ids(saved: Value, version: &str, now: i64) -> Vec<String> {
        let plan = plan_at(&saved, version, now);
        plan.showing.into_iter().map(|a| a.id).collect()
    }

    #[test]
    fn an_immediate_broadcast_shows_only_while_active() {
        let saved = |active: bool| {
            json!({"broadcast": {"id": "bc_1", "title": " Bảo trì ", "content": "23h", "type": "alert", "active": active}})
        };
        let plan = plan_at(&saved(true), "2.0.9", 0);
        assert_eq!(
            plan.showing,
            [AnnouncementDto {
                id: "bc_1".into(),
                title: "Bảo trì".into(),
                content: "23h".into(),
                kind: "alert".into(),
                action_url: None,
            }]
        );
        assert_eq!(plan.next_change_ms, None);
        assert!(ids(saved(false), "2.0.9", 0).is_empty());
    }

    #[test]
    fn missing_or_broken_data_shows_nothing() {
        for saved in [
            Value::Null,
            json!({"broadcast": null, "scheduledBroadcasts": null}),
            json!({"broadcast": {"active": true, "title": "Không có mã"}, "scheduledBroadcasts": [1, {}]}),
            json!({"broadcast": {"id": "bc_1", "active": true, "title": " ", "content": ""}}),
        ] {
            assert!(ids(saved, "2.0.9", 0).is_empty());
        }
    }

    #[test]
    fn only_versions_in_range_see_it() {
        let saved = |min: &str, max: &str| {
            json!({"broadcast": {"id": "b", "title": "t", "active": true, "minVersion": min, "maxVersion": max}})
        };
        assert_eq!(ids(saved("1.0.0", ""), "2.0.9", 0), ["b"]);
        assert_eq!(ids(saved("2.0.9", "2.0.9"), "2.0.9", 0), ["b"]);
        assert!(ids(saved("1.0.0", "1.1.9"), "2.0.9", 0).is_empty());
        assert!(ids(saved("2.0.10", ""), "2.0.9", 0).is_empty());
    }

    #[test]
    fn scheduled_ones_open_and_close_on_time() {
        let saved = json!({"scheduledBroadcasts": [
            {"id": "a", "title": "a", "startsAt": 1000, "endsAt": 2000},
            {"id": "b", "title": "b", "startsAt": 1500, "endsAt": 1800},
            {"id": "sai", "title": "sai", "startsAt": 3000, "endsAt": 1200},
            {"id": "thieu", "title": "thiếu giờ"},
        ]});
        let at = |now| (ids(saved.clone(), "2.0.9", now), plan_at(&saved, "2.0.9", now).next_change_ms);
        assert_eq!(at(999), (vec![], Some(1)));
        assert_eq!(at(1000), (vec!["a".to_string()], Some(500)));
        assert_eq!(at(1500), (vec!["a".to_string(), "b".to_string()], Some(300)));
        assert_eq!(at(2000), (vec![], None));
    }

    #[test]
    fn only_spytify_links_get_a_button() {
        for good in ["https://spytify.stream/pricing", "https://github.com/anhdangtutien/Spytify/releases"] {
            assert_eq!(trusted_link(good).as_deref(), Some(good));
        }
        for bad in [
            "http://spytify.stream/",
            "https://spytify.stream.evil.com/",
            "https://spytify.stream@evil.com/",
            "https://github.com/someone/Spytify",
            "https://github.com/anhdangtutien/../someone/x",
            "javascript:alert(1)",
            "",
        ] {
            assert_eq!(trusted_link(bad), None, "{bad}");
        }
    }
}
