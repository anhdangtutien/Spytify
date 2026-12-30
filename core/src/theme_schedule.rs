//! Lịch mở theme theo mùa, đặt trong Spytify Admin.
//!
//! Máy chủ chỉ giữ lịch, app tự so với đồng hồ của máy. Lịch đọc được gần nhất
//! nằm trong `local_store`, nên mất mạng thì theme vẫn mở và ẩn đúng ngày.

use serde::Deserialize;
use serde_json::Value;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

const STORE_NAME: &str = "theme_schedule";

/// Theme và cách xử lý khi chưa có lịch. Trùng với `website/api/_theme-schedule.js`.
const THEMES: [(&str, Mode); 2] = [("lunar", Mode::Off), ("christmas", Mode::On)];

#[derive(Debug, Clone, Copy, PartialEq, Deserialize)]
#[serde(rename_all = "lowercase")]
enum Mode {
    Off,
    On,
    Scheduled,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Entry {
    mode: Mode,
    #[serde(default)]
    invite: bool,
    starts_at: Option<i64>,
    ends_at: Option<i64>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct ThemeSeasonDto {
    pub theme: String,
    pub open: bool,
    /// Mã của đợt đang mời dùng thử. Null khi không mời.
    pub invite_id: Option<String>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct ThemePlanDto {
    pub seasons: Vec<ThemeSeasonDto>,
    /// Số mili giây tới lần mở hoặc đóng kế tiếp.
    pub next_change_ms: Option<i64>,
}

fn plan_at(schedule: &Value, now: i64) -> ThemePlanDto {
    let mut next: Option<i64> = None;
    let seasons = THEMES
        .iter()
        .map(|&(theme, fallback)| {
            // Mục hỏng hoặc chế độ lạ của bản sau thì coi như chưa có lịch.
            let entry = Entry::deserialize(&schedule[theme]).unwrap_or(Entry {
                mode: fallback,
                invite: false,
                starts_at: None,
                ends_at: None,
            });
            let open = match (entry.mode, entry.starts_at, entry.ends_at) {
                (Mode::On, ..) => true,
                (Mode::Scheduled, Some(start), Some(end)) if start < end => {
                    let edge = [start, end].into_iter().find(|&at| at > now);
                    next = next.into_iter().chain(edge).min();
                    (start..end).contains(&now)
                }
                _ => false,
            };
            ThemeSeasonDto {
                theme: theme.to_string(),
                open,
                invite_id: (open && entry.invite)
                    .then(|| format!("{theme}:{}", entry.starts_at.unwrap_or(0))),
            }
        })
        .collect();
    ThemePlanDto {
        seasons,
        next_change_ms: next.map(|at| at - now),
    }
}

/// Theme nào đang mở lúc này, theo lịch đã lưu trên máy.
pub fn current_plan() -> ThemePlanDto {
    let schedule = crate::local_store::load(STORE_NAME)
        .ok()
        .flatten()
        .and_then(|text| serde_json::from_str(&text).ok())
        .unwrap_or(Value::Null);
    plan_at(&schedule, now_ms())
}

pub(crate) fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_millis() as i64)
}

/// Lấy lịch mới từ máy chủ, kèm thông báo của Admin vì cùng nằm trong một cấu
/// hình. Không đọc được thì giữ bản cũ.
pub async fn refresh() -> Result<(), String> {
    let client = reqwest::Client::builder()
        .user_agent("Spytify")
        .timeout(Duration::from_secs(8))
        .build()
        .map_err(|e| e.to_string())?;
    let config = crate::updater::fetch_remote_config(&client)
        .await
        .ok_or("remote config unavailable")?;
    crate::announcements::save(&config)?;
    crate::local_store::save(STORE_NAME, &config["themeSchedule"].to_string())
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn open(plan: &ThemePlanDto, theme: &str) -> bool {
        plan.seasons.iter().any(|s| s.theme == theme && s.open)
    }

    #[test]
    fn without_a_schedule_only_christmas_is_open() {
        for schedule in [Value::Null, json!({"lunar": {"mode": "later"}, "christmas": 1})] {
            let plan = plan_at(&schedule, 100);
            assert!(!open(&plan, "lunar"));
            assert!(open(&plan, "christmas"));
            assert!(plan.seasons.iter().all(|s| s.invite_id.is_none()));
            assert_eq!(plan.next_change_ms, None);
        }
    }

    #[test]
    fn a_season_opens_and_closes_on_time() {
        let schedule = json!({
            "lunar": {"mode": "scheduled", "invite": true, "startsAt": 1000, "endsAt": 2000},
            "christmas": {"mode": "scheduled", "startsAt": 1500, "endsAt": 1800},
        });
        let at = |now| plan_at(&schedule, now);
        assert!(!open(&at(999), "lunar"));
        assert_eq!(at(999).next_change_ms, Some(1));
        assert!(open(&at(1000), "lunar"));
        assert_eq!(at(1000).seasons[0].invite_id.as_deref(), Some("lunar:1000"));
        assert_eq!(at(1000).next_change_ms, Some(500));
        assert!(open(&at(1500), "christmas"));
        assert_eq!(at(1500).seasons[1].invite_id, None);
        assert!(open(&at(1999), "lunar"));
        assert!(!open(&at(2000), "lunar"));
        assert_eq!(at(2000).next_change_ms, None);
    }

    #[test]
    fn manual_switches_ignore_dates() {
        let plan = plan_at(
            &json!({
                "lunar": {"mode": "on", "invite": true, "startsAt": 5000},
                "christmas": {"mode": "off", "invite": true},
            }),
            100,
        );
        assert!(open(&plan, "lunar"));
        assert!(!open(&plan, "christmas"));
        assert_eq!(plan.seasons[1].invite_id, None);
    }
}
