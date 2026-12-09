use crate::db::DatabaseManager;
use crate::env_config::FerrumCloudConfig;
use crate::models::{Track, TrackSource};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::time::Duration;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CloudAuthProfile {
    pub id: String,
    #[serde(default)]
    pub username: String,
    #[serde(default)]
    pub email: Option<String>,
    #[serde(default)]
    pub display_name: String,
    #[serde(default)]
    pub avatar: Option<String>,
    #[serde(default)]
    pub bio: Option<String>,
    #[serde(default)]
    pub accent_color: Option<String>,
    #[serde(default)]
    pub theme_mode: Option<String>,
    #[serde(default)]
    pub password_hash: String,
    #[serde(default)]
    pub salt: String,
}

#[derive(Debug, Clone, Default)]
pub struct CloudSyncBundle {
    pub display_name: Option<String>,
    pub bio: Option<String>,
    pub accent_color: Option<String>,
    pub theme_mode: Option<String>,
    pub albums: Vec<(String, String, Vec<Track>)>,
    pub favorites: Vec<Track>,
    pub history: Vec<Track>,
}

pub fn validate_auth_inputs(identifier: &str, password: &str, is_register: bool) -> Result<(), String> {
    let clean_id = identifier.trim();
    if clean_id.is_empty() {
        return Err("Vui lòng nhập tên tài khoản hoặc email.".to_string());
    }
    if is_register && clean_id.trim_start_matches('@').len() < 3 {
        return Err("Tên tài khoản phải có ít nhất 3 ký tự.".to_string());
    }
    if is_register {
        if password.len() < 6 {
            return Err("Mật khẩu đăng ký phải từ 6 ký tự trở lên.".to_string());
        }
    } else if password.is_empty() {
        return Err("Vui lòng nhập mật khẩu.".to_string());
    }
    Ok(())
}

pub fn parse_cloud_track_value(val: &Value) -> Option<Track> {
    if let Ok(tr) = serde_json::from_value::<Track>(val.clone()) {
        if !tr.path_or_url.trim().is_empty() {
            return Some(tr);
        }
    }
    let path_or_url = val
        .get("path_or_url")
        .or_else(|| val.get("track_id"))
        .and_then(|v| v.as_str())?
        .to_string();
    if path_or_url.trim().is_empty() {
        return None;
    }
    let src_raw = val
        .get("source")
        .and_then(|v| v.as_str())
        .unwrap_or("youtube")
        .to_lowercase();
    let source = match src_raw.as_str() {
        "audius" => TrackSource::Audius,
        "soundcloud" => TrackSource::SoundCloud,
        "local" => TrackSource::Local,
        _ => TrackSource::YouTube,
    };
    Some(Track {
        id: val
            .get("id")
            .or_else(|| val.get("track_id"))
            .and_then(|v| v.as_str())
            .unwrap_or(&path_or_url)
            .to_string(),
        title: val
            .get("title")
            .or_else(|| val.get("track_title"))
            .and_then(|v| v.as_str())
            .unwrap_or("Unknown Track")
            .to_string(),
        artist: val
            .get("artist")
            .and_then(|v| v.as_str())
            .unwrap_or("Unknown Artist")
            .to_string(),
        album: val
            .get("album")
            .and_then(|v| v.as_str())
            .unwrap_or("Cloud Sync")
            .to_string(),
        duration_secs: val
            .get("duration_secs")
            .and_then(|v| v.as_u64())
            .unwrap_or(0),
        path_or_url,
        cover_art: val
            .get("cover_art")
            .and_then(|v| v.as_str())
            .map(|s| s.to_string()),
        source,
        file_size_bytes: None,
    })
}

fn build_client() -> Result<reqwest::Client, String> {
    reqwest::Client::builder()
        .timeout(Duration::from_secs(12))
        .build()
        .map_err(|e| format!("HTTP client: {e}"))
}

pub async fn cloud_login(
    cfg: FerrumCloudConfig,
    identifier: &str,
    password: &str,
) -> Result<CloudAuthProfile, String> {
    if !cfg.is_supabase_ready() {
        return Err("Chưa cấu hình kết nối đám mây.".to_string());
    }
    let clean_id = identifier.trim().to_lowercase();
    let clean_u = clean_id.trim_start_matches('@');
    let client = build_client()?;
    let url = format!(
        "{}/rest/v1/spytify_profiles?select=id,username,email,display_name,avatar,bio,accent_color,theme_mode,password_hash,salt&or=(username.ilike.{clean_u},email.ilike.{clean_id})&limit=1",
        cfg.supabase_url
    );
    let resp = client
        .get(&url)
        .header("apikey", &cfg.supabase_anon_key)
        .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
        .send()
        .await
        .map_err(|e| format!("Lỗi kết nối máy chủ: {e}"))?;

    if !resp.status().is_success() {
        let code = resp.status().as_u16();
        return Err(format!("Máy chủ từ chối đăng nhập ({code})"));
    }

    let rows: Vec<CloudAuthProfile> = resp
        .json()
        .await
        .map_err(|e| format!("Giải mã hồ sơ thất bại: {e}"))?;
    let profile = rows
        .into_iter()
        .next()
        .ok_or_else(|| "Không tìm thấy tài khoản trên đám mây.".to_string())?;

    if profile.password_hash.is_empty() || profile.salt.is_empty() {
        return Err("Tài khoản này chưa thiết lập mật khẩu đám mây.".to_string());
    }
    let computed = DatabaseManager::hash_password(password, &profile.salt);
    if computed != profile.password_hash {
        return Err("Tài khoản / Email hoặc mật khẩu không chính xác.".to_string());
    }
    Ok(profile)
}

pub async fn cloud_register(
    cfg: FerrumCloudConfig,
    id: &str,
    username: &str,
    email: Option<&str>,
    display_name: &str,
    password_hash: &str,
    salt: &str,
) -> Result<(), String> {
    if !cfg.is_supabase_ready() {
        return Ok(());
    }
    let client = build_client()?;
    let url = format!("{}/rest/v1/spytify_profiles", cfg.supabase_url);
    let body = json!({
        "id": id,
        "username": username,
        "email": email,
        "display_name": display_name,
        "password_hash": password_hash,
        "salt": salt,
    });
    let resp = client
        .post(&url)
        .header("apikey", &cfg.supabase_anon_key)
        .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
        .header("Prefer", "resolution=merge-duplicates,return=minimal")
        .json(&body)
        .send()
        .await
        .map_err(|e| format!("Đồng bộ đăng ký thất bại: {e}"))?;

    if !resp.status().is_success() {
        let code = resp.status().as_u16();
        let txt = resp.text().await.unwrap_or_default();
        return Err(format!("Cloud register ({code}): {txt}"));
    }
    Ok(())
}

pub async fn cloud_login_or_create_google_user(
    cfg: FerrumCloudConfig,
    google_id: &str,
    email: &str,
    display_name: &str,
    avatar: Option<&str>,
) -> Result<CloudAuthProfile, String> {
    if !cfg.is_supabase_ready() {
        return Err("Chưa cấu hình kết nối đám mây.".to_string());
    }
    let clean_email = email.trim().to_lowercase();
    let client = build_client()?;
    let lookup_url = format!(
        "{}/rest/v1/spytify_profiles?select=id,username,email,display_name,avatar,bio,accent_color,theme_mode,password_hash,salt&email=ilike.{clean_email}&limit=1",
        cfg.supabase_url
    );
    let resp = client
        .get(&lookup_url)
        .header("apikey", &cfg.supabase_anon_key)
        .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
        .send()
        .await
        .map_err(|e| format!("Tra cứu hồ sơ Google thất bại: {e}"))?;
    if resp.status().is_success() {
        let rows: Vec<CloudAuthProfile> = resp.json().await.unwrap_or_default();
        if let Some(mut existing) = rows.into_iter().next() {
            if existing.avatar.is_none() {
                if let Some(av) = avatar {
                    let patch_url = format!("{}/rest/v1/spytify_profiles?id=eq.{}", cfg.supabase_url, existing.id);
                    let _ = client
                        .patch(&patch_url)
                        .header("apikey", &cfg.supabase_anon_key)
                        .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
                        .header("Prefer", "return=minimal")
                        .json(&json!({ "avatar": av }))
                        .send()
                        .await;
                    existing.avatar = Some(av.to_string());
                }
            }
            return Ok(existing);
        }
    }

    let raw_prefix = clean_email.split('@').next().unwrap_or("listener");
    let clean_base: String = raw_prefix
        .chars()
        .filter(|c| c.is_ascii_alphanumeric() || *c == '_')
        .take(16)
        .collect();
    let base_uname = if clean_base.len() >= 3 {
        clean_base
    } else {
        "spytify_user".to_string()
    };
    let suffix = &uuid::Uuid::new_v4().to_string()[..4];
    let username = format!("{base_uname}_{suffix}");
    let uid = if !google_id.trim().is_empty() {
        format!("usr_g_{}", &google_id.chars().filter(|c| c.is_ascii_alphanumeric()).take(18).collect::<String>())
    } else {
        format!("usr_g_{}", uuid::Uuid::new_v4().simple())
    };
    let salt = uuid::Uuid::new_v4().to_string();
    let pass_hash = DatabaseManager::hash_password(&uuid::Uuid::new_v4().to_string(), &salt);
    let disp = if display_name.trim().is_empty() {
        username.clone()
    } else {
        display_name.trim().to_string()
    };

    let insert_url = format!("{}/rest/v1/spytify_profiles", cfg.supabase_url);
    let payload = json!({
        "id": uid,
        "username": username,
        "email": clean_email,
        "display_name": disp,
        "avatar": avatar,
        "password_hash": pass_hash,
        "salt": salt,
    });
    let create_resp = client
        .post(&insert_url)
        .header("apikey", &cfg.supabase_anon_key)
        .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
        .header("Prefer", "resolution=merge-duplicates,return=minimal")
        .json(&payload)
        .send()
        .await
        .map_err(|e| format!("Tạo hồ sơ Google trên đám mây thất bại: {e}"))?;
    if !create_resp.status().is_success() {
        let code = create_resp.status().as_u16();
        let txt = create_resp.text().await.unwrap_or_default();
        return Err(format!("Cloud Google signup ({code}): {txt}"));
    }

    Ok(CloudAuthProfile {
        id: uid,
        username,
        email: Some(clean_email),
        display_name: disp,
        avatar: avatar.map(|s| s.to_string()),
        bio: None,
        accent_color: None,
        theme_mode: None,
        password_hash: pass_hash,
        salt,
    })
}

pub async fn cloud_sync_pull(
    cfg: FerrumCloudConfig,
    user_id: &str,
) -> Result<CloudSyncBundle, String> {
    if !cfg.is_supabase_ready() || user_id.is_empty() || user_id == "guest" {
        return Err("Cần đăng nhập tài khoản để tải đồng bộ đám mây.".to_string());
    }
    let client = build_client()?;
    let base = &cfg.supabase_url;
    let key = &cfg.supabase_anon_key;
    let auth = format!("Bearer {key}");

    let p_req = client
        .get(format!("{base}/rest/v1/spytify_profiles?select=display_name,bio,accent_color,theme_mode&id=eq.{user_id}&limit=1"))
        .header("apikey", key)
        .header("Authorization", &auth)
        .send();
    let a_req = client
        .get(format!("{base}/rest/v1/spytify_albums?select=id,title,tracks&user_id=eq.{user_id}"))
        .header("apikey", key)
        .header("Authorization", &auth)
        .send();
    let f_req = client
        .get(format!("{base}/rest/v1/spytify_favorites?select=track_json&user_id=eq.{user_id}"))
        .header("apikey", key)
        .header("Authorization", &auth)
        .send();
    let h_req = client
        .get(format!("{base}/rest/v1/spytify_history?select=track_id,track_title,artist,source,duration_secs,path_or_url,cover_art,track_json&user_id=eq.{user_id}&order=listened_at.desc&limit=30"))
        .header("apikey", key)
        .header("Authorization", &auth)
        .send();

    let (p_res, a_res, f_res, h_res) = tokio::join!(p_req, a_req, f_req, h_req);
    let mut bundle = CloudSyncBundle::default();

    if let Ok(resp) = p_res {
        if resp.status().is_success() {
            let rows: Vec<Value> = resp.json().await.unwrap_or_default();
            if let Some(p) = rows.first() {
                bundle.display_name = p.get("display_name").and_then(|v| v.as_str()).map(|s| s.to_string()).filter(|s| !s.is_empty());
                bundle.bio = p.get("bio").and_then(|v| v.as_str()).map(|s| s.to_string());
                bundle.accent_color = p.get("accent_color").and_then(|v| v.as_str()).map(|s| s.to_string()).filter(|s| !s.is_empty());
                bundle.theme_mode = p.get("theme_mode").and_then(|v| v.as_str()).map(|s| s.to_string()).filter(|s| !s.is_empty());
            }
        }
    }

    if let Ok(resp) = a_res {
        if resp.status().is_success() {
            let rows: Vec<Value> = resp.json().await.unwrap_or_default();
            for r in rows {
                let id = r.get("id").and_then(|v| v.as_str()).unwrap_or("").to_string();
                let title = r.get("title").and_then(|v| v.as_str()).unwrap_or("Album").to_string();
                let tracks: Vec<Track> = r
                    .get("tracks")
                    .and_then(|v| v.as_array())
                    .map(|arr| arr.iter().filter_map(parse_cloud_track_value).collect())
                    .unwrap_or_default();
                if !id.is_empty() {
                    bundle.albums.push((id, title, tracks));
                }
            }
        }
    }

    if let Ok(resp) = f_res {
        if resp.status().is_success() {
            let rows: Vec<Value> = resp.json().await.unwrap_or_default();
            for r in rows {
                if let Some(tj) = r.get("track_json") {
                    if let Some(tr) = parse_cloud_track_value(tj) {
                        bundle.favorites.push(tr);
                    }
                }
            }
        }
    }

    if let Ok(resp) = h_res {
        if resp.status().is_success() {
            let rows: Vec<Value> = resp.json().await.unwrap_or_default();
            for r in rows {
                let parsed = r
                    .get("track_json")
                    .and_then(|tj| {
                        if let Some(s) = tj.as_str() {
                            serde_json::from_str::<Value>(s).ok()
                        } else {
                            Some(tj.clone())
                        }
                    })
                    .and_then(|v| parse_cloud_track_value(&v))
                    .or_else(|| parse_cloud_track_value(&r));
                if let Some(tr) = parsed {
                    bundle.history.push(tr);
                }
            }
        }
    }

    Ok(bundle)
}

#[allow(clippy::too_many_arguments)]
pub async fn cloud_sync_push(
    cfg: FerrumCloudConfig,
    user_id: &str,
    username: &str,
    display_name: &str,
    bio: &str,
    accent_color: &str,
    theme_mode: &str,
    albums: &[(String, String, Vec<Track>)],
    favorites: &[Track],
    history: &[Track],
) -> Result<usize, String> {
    if !cfg.is_supabase_ready() || user_id.is_empty() || user_id == "guest" {
        return Err("Cần đăng nhập tài khoản để đồng bộ lên đám mây.".to_string());
    }
    let client = build_client()?;
    let base = &cfg.supabase_url;
    let key = &cfg.supabase_anon_key;
    let auth = format!("Bearer {key}");

    let prof_body = json!({
        "id": user_id,
        "username": username,
        "display_name": display_name,
        "bio": bio,
        "accent_color": accent_color,
        "theme_mode": theme_mode,
    });
    let resp = client
        .post(format!("{base}/rest/v1/spytify_profiles"))
        .header("apikey", key)
        .header("Authorization", &auth)
        .header("Prefer", "resolution=merge-duplicates,return=minimal")
        .json(&prof_body)
        .send()
        .await
        .map_err(|e| format!("Lỗi đồng bộ hồ sơ: {e}"))?;
    if !resp.status().is_success() {
        return Err(format!("Đồng bộ hồ sơ thất bại ({})", resp.status().as_u16()));
    }

    let mut count = 1usize;

    if !albums.is_empty() {
        let rows: Vec<Value> = albums
            .iter()
            .map(|(id, title, tracks)| {
                json!({
                    "id": id,
                    "user_id": user_id,
                    "title": title,
                    "description": "",
                    "tracks": tracks,
                })
            })
            .collect();
        let _ = client
            .post(format!("{base}/rest/v1/spytify_albums"))
            .header("apikey", key)
            .header("Authorization", &auth)
            .header("Prefer", "resolution=merge-duplicates,return=minimal")
            .json(&rows)
            .send()
            .await;
        count += rows.len();
    }

    if !favorites.is_empty() {
        let rows: Vec<Value> = favorites
            .iter()
            .map(|t| {
                json!({
                    "id": format!("{user_id}_{}", t.id),
                    "user_id": user_id,
                    "track_id": t.id,
                    "track_json": t,
                })
            })
            .collect();
        let _ = client
            .post(format!("{base}/rest/v1/spytify_favorites"))
            .header("apikey", key)
            .header("Authorization", &auth)
            .header("Prefer", "resolution=merge-duplicates,return=minimal")
            .json(&rows)
            .send()
            .await;
        count += rows.len();
    }

    if !history.is_empty() {
        let rows: Vec<Value> = history
            .iter()
            .take(25)
            .enumerate()
            .map(|(idx, t)| {
                let src = match t.source {
                    TrackSource::YouTube => "youtube",
                    TrackSource::Audius => "audius",
                    TrackSource::SoundCloud => "soundcloud",
                    TrackSource::Local => "local",
                };
                json!({
                    "id": format!("{user_id}_hist_{}_{}", t.id, idx),
                    "user_id": user_id,
                    "track_id": t.id,
                    "track_title": t.title,
                    "artist": t.artist,
                    "source": src,
                    "duration_secs": t.duration_secs,
                    "path_or_url": t.path_or_url,
                    "cover_art": t.cover_art,
                    "track_json": t,
                })
            })
            .collect();
        let _ = client
            .post(format!("{base}/rest/v1/spytify_history"))
            .header("apikey", key)
            .header("Authorization", &auth)
            .header("Prefer", "resolution=merge-duplicates,return=minimal")
            .json(&rows)
            .send()
            .await;
        count += rows.len();
    }

    Ok(count)
}

pub async fn cloud_delete_album(
    cfg: FerrumCloudConfig,
    user_id: &str,
    album_id: &str,
) -> Result<(), String> {
    let clean_aid = album_id.trim();
    if !cfg.is_supabase_ready()
        || user_id.is_empty()
        || user_id == "guest"
        || clean_aid.is_empty()
    {
        return Ok(());
    }
    let client = build_client()?;
    let url = format!(
        "{}/rest/v1/spytify_albums?user_id=eq.{}&id=eq.{}",
        cfg.supabase_url, user_id, clean_aid
    );
    let resp = client
        .delete(&url)
        .header("apikey", &cfg.supabase_anon_key)
        .header("Authorization", format!("Bearer {}", cfg.supabase_anon_key))
        .send()
        .await
        .map_err(|e| format!("Xóa album trên đám mây thất bại: {e}"))?;
    if !resp.status().is_success() {
        return Err(format!("Cloud DELETE album ({})", resp.status().as_u16()));
    }
    Ok(())
}

pub fn merge_cloud_albums_respecting_tombstones<T, F>(
    local: Vec<T>,
    cloud: Vec<T>,
    deleted_ids: &std::collections::HashSet<String>,
    id_fn: F,
) -> Vec<T>
where
    F: Fn(&T) -> &str,
{
    let mut out = Vec::new();
    let mut seen = std::collections::HashSet::new();
    for item in local {
        let id = id_fn(&item).to_string();
        if !deleted_ids.contains(&id) && seen.insert(id) {
            out.push(item);
        }
    }
    for item in cloud {
        let id = id_fn(&item).to_string();
        if !deleted_ids.contains(&id) && seen.insert(id) {
            out.push(item);
        }
    }
    out
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PasswordStrengthEval {
    pub is_valid: bool,
    pub score: u8,
    pub min_length: bool,
    pub max_length: bool,
    pub has_letter: bool,
    pub has_number: bool,
    pub has_special: bool,
    pub has_mixed_case: bool,
}

/// Evaluates password compliance (letters + numbers required, 8-64 chars) and strength tier (0..=4).
pub fn evaluate_password_strength(password: &str) -> PasswordStrengthEval {
    let len = password.chars().count();
    let min_length = len >= 8;
    let max_length = len <= 64;
    let has_letter = password.chars().any(|c| c.is_ascii_alphabetic());
    let has_number = password.chars().any(|c| c.is_ascii_digit());
    let has_special = password
        .chars()
        .any(|c| !c.is_ascii_alphanumeric() && !c.is_whitespace());
    let has_mixed_case = password.chars().any(|c| c.is_ascii_lowercase())
        && password.chars().any(|c| c.is_ascii_uppercase());

    let is_valid = min_length && max_length && has_letter && has_number;
    let score = if len == 0 {
        0
    } else if !is_valid {
        1
    } else if has_special && len >= 10 && (has_mixed_case || len >= 12) {
        4
    } else if has_special || (has_mixed_case && len >= 10) || len >= 12 {
        3
    } else {
        2
    };

    PasswordStrengthEval {
        is_valid,
        score,
        min_length,
        max_length,
        has_letter,
        has_number,
        has_special,
        has_mixed_case,
    }
}

/// Case-insensitively matches account delete confirmation against `@username` or `username`.
pub fn matches_delete_confirmation(input: &str, username: &str) -> bool {
    let clean_user = username.trim().trim_start_matches('@').to_ascii_lowercase();
    if clean_user.is_empty() {
        return false;
    }
    let clean_input = input.trim().trim_start_matches('@').to_ascii_lowercase();
    clean_input == clean_user
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn validates_auth_inputs_properly() {
        assert!(validate_auth_inputs("", "123456", false).is_err());
        assert!(validate_auth_inputs("ab", "123456", true).is_err());
        assert!(validate_auth_inputs("alice", "123", true).is_err());
        assert!(validate_auth_inputs("alice", "123456", true).is_ok());
        assert!(validate_auth_inputs("alice@spytify.app", "pw", false).is_ok());
    }

    #[test]
    fn parses_ts_and_rust_cloud_track_variants() {
        let ts_json = json!({
            "id": "yt_abc",
            "title": "Nightcall",
            "artist": "Kavinsky",
            "source": "youtube",
            "duration_secs": 256,
            "path_or_url": "MV_3Dpw-BRY"
        });
        let tr = parse_cloud_track_value(&ts_json).expect("should parse TS track");
        assert_eq!(tr.title, "Nightcall");
        assert_eq!(tr.source, TrackSource::YouTube);

        let rust_json = json!({
            "id": "au_1",
            "title": "Resonance",
            "artist": "HOME",
            "album": "Odyssey",
            "duration_secs": 212,
            "path_or_url": "au_1",
            "cover_art": null,
            "source": "Audius",
            "file_size_bytes": null
        });
        let tr2 = parse_cloud_track_value(&rust_json).expect("should parse Rust track");
        assert_eq!(tr2.source, TrackSource::Audius);
        assert_eq!(tr2.duration_secs, 212);
    }

    #[test]
    fn album_tombstones_prevent_deleted_cloud_albums_from_resurrecting() {
        let mut deleted = std::collections::HashSet::new();
        deleted.insert("alb_deleted".to_string());
        let local = vec![("alb_local".to_string(), 1), ("alb_deleted".to_string(), 2)];
        let cloud = vec![
            ("alb_deleted".to_string(), 9),
            ("alb_local".to_string(), 3),
            ("alb_remote".to_string(), 4),
        ];
        let merged = merge_cloud_albums_respecting_tombstones(local, cloud, &deleted, |a| &a.0);
        assert_eq!(merged.len(), 2);
        assert_eq!(merged[0].0, "alb_local");
        assert_eq!(merged[1].0, "alb_remote");
    }

    #[test]
    fn evaluates_password_strength_tiers() {
        assert_eq!(evaluate_password_strength("").score, 0);
        let weak = evaluate_password_strength("abc1");
        assert!(!weak.is_valid);
        assert_eq!(weak.score, 1);

        let fair = evaluate_password_strength("abc12345");
        assert!(fair.is_valid);
        assert_eq!(fair.score, 2);

        let strong = evaluate_password_strength("Abc1234567");
        assert!(strong.is_valid);
        assert_eq!(strong.score, 3);

        let very_strong = evaluate_password_strength("Abc12345!@");
        assert!(very_strong.is_valid);
        assert_eq!(very_strong.score, 4);
    }

    #[test]
    fn matches_account_delete_confirmation() {
        assert!(matches_delete_confirmation("@Alice", "alice"));
        assert!(matches_delete_confirmation("  ALICE ", "@alice"));
        assert!(!matches_delete_confirmation("bob", "alice"));
        assert!(!matches_delete_confirmation("alice", ""));
    }
}
