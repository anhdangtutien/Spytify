#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PerformanceMode {
    High,
    Medium,
    Low,
}

impl PerformanceMode {
    pub fn as_str(&self) -> &'static str {
        match self {
            PerformanceMode::High => "high",
            PerformanceMode::Medium => "medium",
            PerformanceMode::Low => "low",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "high" => Some(Self::High),
            "medium" => Some(Self::Medium),
            "low" => Some(Self::Low),
            _ => None,
        }
    }

    pub fn normalize_or_medium(raw: &str) -> Self {
        Self::parse(raw).unwrap_or(Self::Medium)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PerformanceProfile {
    pub mode: PerformanceMode,
    pub visualizer_fps: u32,
    pub timeline_fps: u32,
    pub christmas_fps: u32,
    pub low_power_effects: bool,
}

pub fn profile_for(mode: PerformanceMode) -> PerformanceProfile {
    match mode {
        PerformanceMode::High => PerformanceProfile {
            mode,
            visualizer_fps: 120,
            timeline_fps: 60,
            christmas_fps: 60,
            low_power_effects: false,
        },
        PerformanceMode::Medium => PerformanceProfile {
            mode,
            visualizer_fps: 90,
            timeline_fps: 60,
            christmas_fps: 60,
            low_power_effects: false,
        },
        PerformanceMode::Low => PerformanceProfile {
            mode,
            visualizer_fps: 60,
            timeline_fps: 45,
            christmas_fps: 45,
            low_power_effects: true,
        },
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn maps_performance_tiers_matching_v155() {
        let high = profile_for(PerformanceMode::normalize_or_medium("HIGH"));
        assert_eq!(high.visualizer_fps, 120);
        assert_eq!(high.timeline_fps, 60);
        assert!(!high.low_power_effects);

        let med = profile_for(PerformanceMode::normalize_or_medium("unknown"));
        assert_eq!(med.mode, PerformanceMode::Medium);
        assert_eq!(med.visualizer_fps, 90);
        assert!(!med.low_power_effects);

        let low = profile_for(PerformanceMode::normalize_or_medium("low"));
        assert_eq!(low.visualizer_fps, 60);
        assert_eq!(low.timeline_fps, 45);
        assert_eq!(low.christmas_fps, 45);
        assert!(low.low_power_effects);
    }
}
