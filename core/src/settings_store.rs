use crate::discord_rpc::{resolve_client_id, DEFAULT_DISCORD_RPC_CLIENT_ID};
use crate::i18n::set_locale;
use crate::tr_format;
use crate::security::snutify_appdata_dir;
use serde::{Deserialize, Serialize};
use std::fs;
use std::path::Path;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(default)]
pub struct AppSettingsDto {
    pub theme_mode: String,
    pub accent_id: String,
    pub performance_mode: String,
    pub locale: String,
    pub volume: f32,
    pub crossfade_secs: u32,
    pub snow_enabled: bool,
    pub snow_melt_enabled: bool,
    pub discord_rpc_enabled: bool,
    pub discord_client_id: String,
    pub visualizer_style: String,
    pub minimize_to_tray: bool,
    pub launch_at_startup: bool,
    pub profile_avatar_path: String,
    pub profile_banner_path: String,
    pub profile_avatar_preset: i32,
    pub preamp_db: f32,
    pub spatial_3d: bool,
    pub eq_enabled: bool,
    /// Mức của 10 dải EQ, tính bằng dB.
    pub eq_bands: Vec<f32>,
}

impl Default for AppSettingsDto {
    fn default() -> Self {
        Self {
            theme_mode: "liquidGlassDark".to_string(),
            accent_id: "rose".to_string(),
            performance_mode: "medium".to_string(),
            locale: "en".to_string(),
            volume: 0.8,
            crossfade_secs: 12,
            snow_enabled: true,
            snow_melt_enabled: true,
            discord_rpc_enabled: false,
            discord_client_id: DEFAULT_DISCORD_RPC_CLIENT_ID.to_string(),
            visualizer_style: "bars".to_string(),
            minimize_to_tray: false,
            launch_at_startup: false,
            profile_avatar_path: String::new(),
            profile_banner_path: String::new(),
            profile_avatar_preset: 0,
            preamp_db: 0.0,
            spatial_3d: false,
            eq_enabled: true,
            eq_bands: vec![0.0; 10],
        }
    }
}

pub fn load_settings_from_path(path: &Path) -> AppSettingsDto {
    let Ok(raw) = fs::read_to_string(path) else {
        return AppSettingsDto::default();
    };
    let mut settings = serde_json::from_str::<AppSettingsDto>(&raw).unwrap_or_default();
    settings.discord_client_id = resolve_client_id(&settings.discord_client_id).to_string();
    settings
}

pub fn save_settings_to_path(path: &Path, settings: &AppSettingsDto) -> Result<(), String> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).map_err(|e| tr_format!("Không tạo được thư mục settings: {e}", "Couldn't create the settings folder: {e}"))?;
    }
    let json = serde_json::to_string_pretty(settings).map_err(|e| e.to_string())?;
    let tmp = path.with_extension("json.tmp");
    fs::write(&tmp, json.as_bytes()).map_err(|e| tr_format!("Lỗi ghi settings tạm: {e}", "Couldn't write the settings: {e}"))?;
    fs::rename(&tmp, path).map_err(|e| {
        let _ = fs::remove_file(&tmp);
        tr_format!("Lỗi lưu settings: {e}", "Couldn't save the settings: {e}")
    })
}

pub fn load_settings() -> AppSettingsDto {
    let settings = load_settings_from_path(&snutify_appdata_dir().join("ferrum_settings.json"));
    set_locale(&settings.locale);
    settings
}

pub fn save_settings(settings: &AppSettingsDto) -> Result<(), String> {
    set_locale(&settings.locale);
    save_settings_to_path(
        &snutify_appdata_dir().join("ferrum_settings.json"),
        settings,
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn settings_roundtrip_and_default_fallback() {
        let missing = std::env::temp_dir().join("nonexistent_ferrum_settings_xyz.json");
        let defaults = load_settings_from_path(&missing);
        assert_eq!(defaults.theme_mode, "liquidGlassDark");
        assert_eq!(defaults.locale, "en");
        assert_eq!(defaults.crossfade_secs, 12);
        assert_eq!(defaults.visualizer_style, "bars");

        let dir = std::env::temp_dir().join(format!("ferrum_cfg_test_{}", std::process::id()));
        let path = dir.join("ferrum_settings.json");
        let custom = AppSettingsDto {
            theme_mode: "christmasLight".to_string(),
            accent_id: "sky".to_string(),
            locale: "vi".to_string(),
            crossfade_secs: 6,
            eq_enabled: false,
            eq_bands: vec![6.0, 5.0, 3.0, 1.0, 0.0, 0.0, 0.0, 1.0, 1.0, -2.0],
            visualizer_style: "dots".to_string(),
            ..AppSettingsDto::default()
        };
        save_settings_to_path(&path, &custom).unwrap();
        let loaded = load_settings_from_path(&path);
        assert_eq!(loaded, custom);

        fs::write(&path, r#"{"discord_client_id":"1580652090123456789"}"#).unwrap();
        let repaired = load_settings_from_path(&path);
        assert_eq!(repaired.discord_client_id, DEFAULT_DISCORD_RPC_CLIENT_ID);
        // File của bản cũ chưa có EQ.
        assert!(repaired.eq_enabled);
        assert_eq!(repaired.eq_bands, [0.0; 10]);
        let _ = fs::remove_dir_all(&dir);
    }
}
