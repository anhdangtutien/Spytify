use std::collections::HashMap;
use std::path::PathBuf;

#[derive(Debug, Clone, Default)]
pub struct FerrumCloudConfig {
    pub supabase_url: String,
    pub supabase_anon_key: String,
    pub livekit_url: String,
    pub livekit_api_key: String,
    pub livekit_api_secret: String,
}

pub fn clean_supabase_url(raw: &str) -> String {
    let mut s = raw
        .trim()
        .trim_matches(|c| c == '"' || c == '\'')
        .trim()
        .trim_end_matches('/')
        .to_string();

    if s.len() >= 8 && s[s.len() - 8..].eq_ignore_ascii_case("/rest/v1") {
        s.truncate(s.len() - 8);
    }

    s.trim_end_matches('/').to_string()
}

pub fn parse_dotenv_str(content: &str) -> HashMap<String, String> {
    let mut map = HashMap::new();
    for raw_line in content.lines() {
        let line = raw_line.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let line = line.strip_prefix("export ").unwrap_or(line).trim();
        let Some((k, v)) = line.split_once('=') else {
            continue;
        };
        let key = k.trim();
        if key.is_empty() {
            continue;
        }
        let val = v.trim();
        let unquoted = if (val.starts_with('"') && val.ends_with('"') && val.len() >= 2)
            || (val.starts_with('\'') && val.ends_with('\'') && val.len() >= 2)
        {
            &val[1..val.len() - 1]
        } else {
            val
        };
        map.insert(key.to_string(), unquoted.trim().to_string());
    }
    map
}

fn candidate_env_paths() -> Vec<PathBuf> {
    let mut paths = vec![
        PathBuf::from("ferrum-desktop/.env"),
        PathBuf::from(".env"),
    ];
    if let Ok(exe) = std::env::current_exe() {
        if let Some(dir) = exe.parent() {
            paths.push(dir.join(".env"));
            if let Some(parent2) = dir.parent().and_then(|p| p.parent()) {
                paths.push(parent2.join(".env"));
            }
        }
    }
    paths
}

fn resolve_key(file_vars: &HashMap<String, String>, primary: &str, fallback: &str) -> String {
    for key in [primary, fallback] {
        if let Ok(val) = std::env::var(key) {
            let trimmed = val.trim();
            if !trimmed.is_empty() {
                return trimmed.to_string();
            }
        }
    }
    for key in [primary, fallback] {
        if let Some(val) = file_vars.get(key) {
            let trimmed = val.trim();
            if !trimmed.is_empty() {
                return trimmed.to_string();
            }
        }
    }
    String::new()
}

impl FerrumCloudConfig {
    pub fn load() -> Self {
        let mut merged_file_vars = HashMap::new();
        for path in candidate_env_paths() {
            if let Ok(raw) = std::fs::read_to_string(&path) {
                for (k, v) in parse_dotenv_str(&raw) {
                    merged_file_vars.entry(k).or_insert(v);
                }
            }
        }

        let supabase_url = clean_supabase_url(&resolve_key(
            &merged_file_vars,
            "FERRUM_SUPABASE_URL",
            "VITE_SUPABASE_URL",
        ));
        let supabase_anon_key = resolve_key(
            &merged_file_vars,
            "FERRUM_SUPABASE_ANON_KEY",
            "VITE_SUPABASE_ANON_KEY",
        );
        let livekit_url = resolve_key(&merged_file_vars, "FERRUM_LIVEKIT_URL", "LIVEKIT_URL")
            .trim_end_matches('/')
            .to_string();
        let livekit_api_key =
            resolve_key(&merged_file_vars, "FERRUM_LIVEKIT_API_KEY", "LIVEKIT_API_KEY");
        let livekit_api_secret = resolve_key(
            &merged_file_vars,
            "FERRUM_LIVEKIT_API_SECRET",
            "LIVEKIT_API_SECRET",
        );

        Self {
            supabase_url,
            supabase_anon_key,
            livekit_url,
            livekit_api_key,
            livekit_api_secret,
        }
    }

    pub fn is_supabase_ready(&self) -> bool {
        !self.supabase_url.is_empty() && !self.supabase_anon_key.is_empty()
    }

    pub fn is_livekit_ready(&self) -> bool {
        !self.livekit_url.is_empty()
            && !self.livekit_api_key.is_empty()
            && !self.livekit_api_secret.is_empty()
    }

    pub fn realtime_ws_url(&self) -> Option<String> {
        if !self.is_supabase_ready() {
            return None;
        }
        let base = if let Some(rest) = self.supabase_url.strip_prefix("https://") {
            format!("wss://{rest}")
        } else if let Some(rest) = self.supabase_url.strip_prefix("http://") {
            format!("ws://{rest}")
        } else if self.supabase_url.starts_with("wss://") || self.supabase_url.starts_with("ws://")
        {
            self.supabase_url.clone()
        } else {
            format!("wss://{}", self.supabase_url)
        };
        Some(format!(
            "{base}/realtime/v1/websocket?apikey={}&vsn=1.0.0",
            self.supabase_anon_key
        ))
    }

    #[allow(dead_code)]
    pub fn supabase_host_label(&self) -> String {
        host_from_url(&self.supabase_url).unwrap_or_else(|| "Chưa cấu hình".to_string())
    }

    #[allow(dead_code)]
    pub fn livekit_host_label(&self) -> String {
        host_from_url(&self.livekit_url).unwrap_or_else(|| "Chưa cấu hình".to_string())
    }
}

#[allow(dead_code)]
fn host_from_url(url: &str) -> Option<String> {
    let trimmed = url.trim();
    if trimmed.is_empty() {
        return None;
    }
    let without_scheme = trimmed
        .split_once("://")
        .map(|(_, rest)| rest)
        .unwrap_or(trimmed);
    let host = without_scheme.split('/').next().unwrap_or("");
    if host.is_empty() {
        None
    } else {
        Some(host.to_string())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cleans_supabase_url_variants() {
        assert_eq!(
            clean_supabase_url(" \"https://abc.supabase.co/rest/v1/\" "),
            "https://abc.supabase.co"
        );
        assert_eq!(
            clean_supabase_url("https://abc.supabase.co/REST/V1"),
            "https://abc.supabase.co"
        );
        assert_eq!(
            clean_supabase_url("https://abc.supabase.co///"),
            "https://abc.supabase.co"
        );
    }

    #[test]
    fn parses_dotenv_lines_and_comments() {
        let raw = r#"
# Dev config
FERRUM_SUPABASE_URL="https://demo.supabase.co/rest/v1/"
export FERRUM_SUPABASE_ANON_KEY='sb_publishable_123'
INVALID_LINE
FERRUM_LIVEKIT_URL=wss://demo.livekit.cloud
"#;
        let vars = parse_dotenv_str(raw);
        assert_eq!(
            vars.get("FERRUM_SUPABASE_URL").unwrap(),
            "https://demo.supabase.co/rest/v1/"
        );
        assert_eq!(
            vars.get("FERRUM_SUPABASE_ANON_KEY").unwrap(),
            "sb_publishable_123"
        );
        assert_eq!(vars.get("FERRUM_LIVEKIT_URL").unwrap(), "wss://demo.livekit.cloud");
        assert!(!vars.contains_key("INVALID_LINE"));
    }

    #[test]
    fn builds_supabase_realtime_ws_url() {
        let cfg = FerrumCloudConfig {
            supabase_url: "https://demo.supabase.co".to_string(),
            supabase_anon_key: "sb_pub_key".to_string(),
            ..Default::default()
        };
        assert_eq!(
            cfg.realtime_ws_url().unwrap(),
            "wss://demo.supabase.co/realtime/v1/websocket?apikey=sb_pub_key&vsn=1.0.0"
        );
        assert_eq!(cfg.supabase_host_label(), "demo.supabase.co");
    }
}
