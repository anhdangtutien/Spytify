pub const DEFAULT_SUPABASE_URL: &str = "https://ggfbbmdyughnhrmyrwea.supabase.co";
pub const DEFAULT_SUPABASE_ANON_KEY: &str = "sb_publishable_v6t5_lUSc8snoAtuntaWKQ_TBTh4nUT";
pub const DEFAULT_API_ORIGIN: &str = "https://www.spytify.stream";

pub fn supabase_url() -> String {
    std::env::var("SPYTIFY_SUPABASE_URL")
        .ok()
        .map(|s| s.trim().trim_end_matches('/').to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| DEFAULT_SUPABASE_URL.to_string())
}

pub fn supabase_anon_key() -> String {
    std::env::var("SPYTIFY_SUPABASE_ANON_KEY")
        .ok()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| DEFAULT_SUPABASE_ANON_KEY.to_string())
}

pub fn api_origin() -> String {
    std::env::var("SPYTIFY_API_ORIGIN")
        .ok()
        .map(|s| s.trim().trim_end_matches('/').to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| DEFAULT_API_ORIGIN.to_string())
}
