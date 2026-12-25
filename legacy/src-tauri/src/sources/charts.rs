use crate::models::{SearchResult, TrackSource};
use std::collections::{HashMap, HashSet};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
use tokio::sync::Semaphore;

const CACHE_TTL_SECS: u64 = 3600;

static CHART_CACHE: OnceLock<Mutex<HashMap<String, (Instant, Vec<SearchResult>)>>> =
    OnceLock::new();

#[derive(Debug, Clone)]
struct ChartEntry {
    title: String,
    artist: String,
    artwork: Option<String>,
}

/// Computes the current UTC calendar year from system clock without external date crates.
/// Uses Howard Hinnant's civil-from-days algorithm.
pub fn current_calendar_year() -> i32 {
    let secs = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(1_767_225_600); // fallback 2026-01-01 UTC
    let z = secs.div_euclid(86_400) + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = (z - era * 146_097) as u64;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365;
    let y = (yoe as i64) + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    (y + if m <= 2 { 1 } else { 0 }) as i32
}

fn upgrade_apple_artwork(url: &str) -> String {
    url.replace("/100x100bb", "/600x600bb")
        .replace("/170x170bb", "/600x600bb")
        .replace("/60x60bb", "/600x600bb")
}

async fn fetch_apple_chart_entries(
    client: &reqwest::Client,
    country: &str,
    limit: usize,
) -> Vec<ChartEntry> {
    // Primary: Apple Music Marketing Tools Most-Played Songs RSS JSON
    let primary_url = format!(
        "https://rss.marketingtools.apple.com/api/v2/{}/music/most-played/{}/songs.json",
        country, limit
    );
    if let Ok(resp) = client
        .get(&primary_url)
        .timeout(Duration::from_secs(7))
        .send()
        .await
    {
        if resp.status().is_success() {
            if let Ok(json) = resp.json::<serde_json::Value>().await {
                if let Some(arr) = json.pointer("/feed/results").and_then(|v| v.as_array()) {
                    let mut entries = Vec::with_capacity(arr.len());
                    for item in arr {
                        let title = item
                            .get("name")
                            .and_then(|v| v.as_str())
                            .map(str::trim)
                            .unwrap_or("");
                        let artist = item
                            .get("artistName")
                            .and_then(|v| v.as_str())
                            .map(str::trim)
                            .unwrap_or("");
                        let artwork = item
                            .get("artworkUrl100")
                            .and_then(|v| v.as_str())
                            .map(upgrade_apple_artwork);
                        if !title.is_empty() && !artist.is_empty() {
                            entries.push(ChartEntry {
                                title: title.to_string(),
                                artist: artist.to_string(),
                                artwork,
                            });
                        }
                    }
                    if !entries.is_empty() {
                        return entries;
                    }
                }
            }
        }
    }

    // Fallback: Classic iTunes RSS Top Songs JSON
    let fallback_url = format!(
        "https://itunes.apple.com/{}/rss/topsongs/limit={}/json",
        country, limit
    );
    if let Ok(resp) = client
        .get(&fallback_url)
        .timeout(Duration::from_secs(7))
        .send()
        .await
    {
        if resp.status().is_success() {
            if let Ok(json) = resp.json::<serde_json::Value>().await {
                if let Some(arr) = json.pointer("/feed/entry").and_then(|v| v.as_array()) {
                    let mut entries = Vec::with_capacity(arr.len());
                    for item in arr {
                        let title = item
                            .pointer("/im:name/label")
                            .and_then(|v| v.as_str())
                            .map(str::trim)
                            .unwrap_or("");
                        let artist = item
                            .pointer("/im:artist/label")
                            .and_then(|v| v.as_str())
                            .map(str::trim)
                            .unwrap_or("");
                        let artwork = item
                            .pointer("/im:image")
                            .and_then(|v| v.as_array())
                            .and_then(|imgs| imgs.last())
                            .and_then(|last| last.get("label"))
                            .and_then(|v| v.as_str())
                            .map(upgrade_apple_artwork);
                        if !title.is_empty() && !artist.is_empty() {
                            entries.push(ChartEntry {
                                title: title.to_string(),
                                artist: artist.to_string(),
                                artwork,
                            });
                        }
                    }
                    if !entries.is_empty() {
                        return entries;
                    }
                }
            }
        }
    }

    Vec::new()
}

async fn resolve_chart_entries_to_youtube(
    entries: Vec<ChartEntry>,
    album_label: &str,
) -> Vec<SearchResult> {
    if entries.is_empty() {
        return Vec::new();
    }

    let semaphore = Arc::new(Semaphore::new(6));
    let label = album_label.to_string();
    let mut handles = Vec::with_capacity(entries.len());

    for (rank_idx, entry) in entries.into_iter().enumerate() {
        let permit = Arc::clone(&semaphore);
        let chart_album = label.clone();
        handles.push(tokio::spawn(async move {
            let _guard = permit.acquire().await.ok()?;
            let query = format!("{} {} official audio", entry.title, entry.artist);
            let yt_results = super::youtube::search_youtube(&query).await.ok()?;
            if yt_results.is_empty() {
                return None;
            }

            // Prefer actual song-length tracks (60..600s) over short clips/long compilations
            let chosen = yt_results
                .iter()
                .find(|r| r.duration_secs >= 60 && r.duration_secs <= 600)
                .or_else(|| yt_results.first())?
                .clone();

            Some((
                rank_idx,
                SearchResult {
                    title: entry.title,
                    artist: entry.artist,
                    album: chart_album,
                    duration_secs: chosen.duration_secs,
                    source: TrackSource::YouTube,
                    url_or_id: chosen.url_or_id,
                    thumbnail: entry.artwork.or(chosen.thumbnail),
                },
            ))
        }));
    }

    let mut ranked: Vec<(usize, SearchResult)> = Vec::new();
    for handle in handles {
        if let Ok(Some(pair)) = handle.await {
            ranked.push(pair);
        }
    }
    ranked.sort_by_key(|(rank, _)| *rank);

    let mut out = Vec::with_capacity(ranked.len());
    let mut seen_ids = HashSet::new();
    let mut seen_titles = HashSet::new();
    for (_, item) in ranked {
        let id_key = item.url_or_id.trim().to_lowercase();
        let title_key = format!(
            "{}::{}",
            item.title.trim().to_lowercase(),
            item.artist.trim().to_lowercase()
        );
        if seen_ids.insert(id_key) && seen_titles.insert(title_key) {
            out.push(item);
        }
    }
    out
}

fn interleave_chart_groups(groups: Vec<Vec<ChartEntry>>, max_len: usize) -> Vec<ChartEntry> {
    let mut result = Vec::new();
    let mut seen = HashSet::new();
    let mut cursor = 0usize;
    loop {
        let mut added_any = false;
        for group in &groups {
            if let Some(item) = group.get(cursor) {
                let key = format!(
                    "{}::{}",
                    item.title.trim().to_lowercase(),
                    item.artist.trim().to_lowercase()
                );
                if seen.insert(key) {
                    result.push(item.clone());
                    if result.len() >= max_len {
                        return result;
                    }
                }
                added_any = true;
            }
        }
        if !added_any {
            break;
        }
        cursor += 1;
    }
    result
}

pub fn filter_song_search_results(results: Vec<SearchResult>) -> Vec<SearchResult> {
    let banned_keywords = [
        "bảng xếp hạng",
        "bxh",
        "ranking",
        "xếp hạng",
        "top 10 ",
        "top 10:",
        "top 10 -",
        "top 20",
        "top 50",
        "top 100",
        "top 100:",
        "top 50:",
        "countdown",
        "leaderboard",
        "compilation",
        "tổng hợp",
        "những bài hát",
        "full album",
        "mixtape",
        "nonstop",
        "liên khúc",
        "review",
        "reaction",
        "mashup",
        "hay nhất mọi thời đại",
        "tuyển tập",
        "ca khúc hay nhất",
        "bài hát hay nhất",
        "best songs of",
        "top songs of",
        "top hits of",
        "billboard hot 100 top",
        "10 hour",
        "1 hour",
        "2 hour",
        "3 hour",
        "podcast",
        "livestream",
        "24/7",
        "trực tiếp",
        "karaoke",
        "beat chuẩn",
    ];

    let mut unique: Vec<SearchResult> = Vec::new();
    for r in results {
        let t = r.title.to_lowercase();
        if banned_keywords.iter().any(|&k| t.contains(k)) {
            continue;
        }
        if r.duration_secs < 60 || r.duration_secs > 480 {
            continue;
        }
        let t_norm = r.title.trim().to_lowercase();
        if !unique
            .iter()
            .any(|u| u.url_or_id == r.url_or_id || u.title.trim().to_lowercase() == t_norm)
        {
            unique.push(r);
        }
    }
    unique
}

pub async fn get_realtime_trending_hits(
    category: &str,
    force_refresh: bool,
) -> Result<Vec<SearchResult>, String> {
    let cat = category.trim().to_lowercase();
    let cache = CHART_CACHE.get_or_init(|| Mutex::new(HashMap::new()));

    if !force_refresh {
        if let Ok(guard) = cache.lock() {
            if let Some((cached_at, cached_items)) = guard.get(&cat) {
                if cached_at.elapsed().as_secs() < CACHE_TTL_SECS && !cached_items.is_empty() {
                    return Ok(cached_items.clone());
                }
            }
        }
    }

    let year = current_calendar_year();
    let client = reqwest::Client::builder()
        .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36")
        .build()
        .map_err(|e| e.to_string())?;

    let results: Vec<SearchResult> = match cat.as_str() {
        "usuk" | "global" => {
            let entries = fetch_apple_chart_entries(&client, "us", 12).await;
            let resolved = resolve_chart_entries_to_youtube(entries, "US Top 10 Chart").await;
            if resolved.len() >= 3 {
                resolved
            } else {
                let raw = super::youtube::search_youtube(&format!(
                    "global top hits {} official music video audio",
                    year
                ))
                .await
                .unwrap_or_default();
                filter_song_search_results(raw)
            }
        }
        "vpop" | "vietnam" => {
            let entries = fetch_apple_chart_entries(&client, "vn", 12).await;
            let resolved =
                resolve_chart_entries_to_youtube(entries, "Vietnam Top 10 Chart").await;
            if resolved.len() >= 3 {
                resolved
            } else {
                let raw = super::youtube::search_youtube(&format!(
                    "vpop thinh hanh {} official music video",
                    year
                ))
                .await
                .unwrap_or_default();
                filter_song_search_results(raw)
            }
        }
        "kpop" => {
            let entries = fetch_apple_chart_entries(&client, "kr", 12).await;
            let resolved = resolve_chart_entries_to_youtube(entries, "Korea Top 10 Chart").await;
            if resolved.len() >= 3 {
                resolved
            } else {
                let raw = super::youtube::search_youtube(&format!(
                    "kpop viral hits {} official mv audio",
                    year
                ))
                .await
                .unwrap_or_default();
                filter_song_search_results(raw)
            }
        }
        "jpop" | "anime" => {
            let anime_query = format!("jpop anime opening hits {} official audio", year);
            let (jp_resolved, anime_raw) = tokio::join!(
                async {
                    let entries = fetch_apple_chart_entries(&client, "jp", 10).await;
                    resolve_chart_entries_to_youtube(entries, "J-Pop & Anime Top 10").await
                },
                async {
                    super::youtube::search_youtube(&anime_query)
                        .await
                        .unwrap_or_default()
                }
            );
            let anime_filtered = filter_song_search_results(anime_raw);

            let mut combined: Vec<SearchResult> = Vec::with_capacity(15);
            let mut seen_ids: HashSet<String> = HashSet::new();
            let mut seen_titles: HashSet<String> = HashSet::new();
            let mut jp_idx = 0usize;
            let mut anime_idx = 0usize;

            let push_unique = |item: &SearchResult,
                               out: &mut Vec<SearchResult>,
                               ids: &mut HashSet<String>,
                               titles: &mut HashSet<String>| {
                if out.len() >= 15 {
                    return;
                }
                let id_key = item.url_or_id.trim().to_lowercase();
                let title_key = item.title.trim().to_lowercase();
                if ids.insert(id_key) && titles.insert(title_key) {
                    out.push(item.clone());
                }
            };

            while combined.len() < 15
                && (jp_idx < jp_resolved.len() || anime_idx < anime_filtered.len())
            {
                for _ in 0..2 {
                    if let Some(item) = jp_resolved.get(jp_idx) {
                        push_unique(item, &mut combined, &mut seen_ids, &mut seen_titles);
                        jp_idx += 1;
                    }
                }
                if let Some(item) = anime_filtered.get(anime_idx) {
                    push_unique(item, &mut combined, &mut seen_ids, &mut seen_titles);
                    anime_idx += 1;
                }
            }

            if combined.len() >= 3 {
                combined
            } else if !anime_filtered.is_empty() {
                anime_filtered
            } else {
                let raw = super::youtube::search_youtube(&format!(
                    "jpop viral hits {} official mv audio",
                    year
                ))
                .await
                .unwrap_or_default();
                filter_song_search_results(raw)
            }
        }
        "kpop_jpop" => {
            let (kr, jp) = tokio::join!(
                fetch_apple_chart_entries(&client, "kr", 6),
                fetch_apple_chart_entries(&client, "jp", 6)
            );
            let entries = interleave_chart_groups(vec![kr, jp], 12);
            let resolved = resolve_chart_entries_to_youtube(entries, "Asia Viral Top 10").await;
            if resolved.len() >= 3 {
                resolved
            } else {
                let raw = super::youtube::search_youtube(&format!(
                    "kpop jpop viral hits {} official mv audio",
                    year
                ))
                .await
                .unwrap_or_default();
                filter_song_search_results(raw)
            }
        }
        "all" => {
            let (us, vn, kr, jp) = tokio::join!(
                fetch_apple_chart_entries(&client, "us", 5),
                fetch_apple_chart_entries(&client, "vn", 4),
                fetch_apple_chart_entries(&client, "kr", 3),
                fetch_apple_chart_entries(&client, "jp", 2)
            );
            let entries = interleave_chart_groups(vec![us, vn, kr, jp], 12);
            let resolved =
                resolve_chart_entries_to_youtube(entries, "Global & Regional Top 10").await;
            if resolved.len() >= 3 {
                resolved
            } else {
                let q_usuk = format!("global top hits {} official music video audio", year);
                let q_asian = format!("kpop jpop viral hits {} official mv audio", year);
                let q_vpop = format!("vpop thinh hanh {} official music video", year);
                let (usuk_res, asian_res, vpop_res) = tokio::join!(
                    super::youtube::search_youtube(&q_usuk),
                    super::youtube::search_youtube(&q_asian),
                    super::youtube::search_youtube(&q_vpop)
                );
                let mut combined = Vec::new();
                if let Ok(u) = usuk_res {
                    combined.extend(u);
                }
                if let Ok(a) = asian_res {
                    combined.extend(a);
                }
                if let Ok(v) = vpop_res {
                    combined.extend(v);
                }
                filter_song_search_results(combined)
            }
        }
        "soundcloud" => {
            super::soundcloud::search_soundcloud(&format!(
                "trending hits remix electronic {}",
                year
            ))
            .await?
        }
        "audius" => super::audius::get_trending_audius(20).await?,
        // Mood & Study categories (keep long-form ambient/lofi/focus mixes intact)
        "lofi" => super::youtube::search_youtube(
            "lofi hip hop radio beats to relax study to live chill",
        )
        .await?,
        "cortisol" | "low_cortisol" => {
            super::youtube::search_youtube(&format!(
                "low cortisol peaceful chill study relax music {}",
                year
            ))
            .await?
        }
        "working" | "deep_focus" => {
            super::youtube::search_youtube(&format!(
                "deep focus music working study coding ambient {}",
                year
            ))
            .await?
        }
        "lockin" | "grind" => {
            super::youtube::search_youtube(&format!(
                "lock in study grind phonk focus beats {}",
                year
            ))
            .await?
        }
        "gym" | "workout" => {
            super::youtube::search_youtube(&format!(
                "gym workout motivation phonk edm bass {}",
                year
            ))
            .await?
        }
        "nightdrive" => {
            super::youtube::search_youtube(&format!(
                "late night drive synthwave phonk chill {}",
                year
            ))
            .await?
        }
        "jazz" => {
            super::youtube::search_youtube(&format!(
                "relaxing coffee jazz chill music {}",
                year
            ))
            .await?
        }
        "classical" => {
            super::youtube::search_youtube("classical piano study masterpiece peaceful").await?
        }
        // Genre categories filtered to individual tracks using dynamic current year
        "edm" | "electronic" => {
            let raw = super::youtube::search_youtube(&format!(
                "edm electronic dance hits {} official audio",
                year
            ))
            .await?;
            filter_song_search_results(raw)
        }
        "hiphop" | "rap" => {
            let raw = super::youtube::search_youtube(&format!(
                "hip hop rap top hits {} official audio",
                year
            ))
            .await?;
            filter_song_search_results(raw)
        }
        "rock" | "metal" => {
            let raw = super::youtube::search_youtube(&format!(
                "rock alternative hits {} official audio",
                year
            ))
            .await?;
            filter_song_search_results(raw)
        }
        "rnb" => {
            let raw = super::youtube::search_youtube(&format!(
                "top r&b soul songs {} official audio",
                year
            ))
            .await?;
            filter_song_search_results(raw)
        }
        "phonk" => {
            let raw = super::youtube::search_youtube(&format!(
                "drift phonk bass hits {} official audio",
                year
            ))
            .await?;
            filter_song_search_results(raw)
        }
        "acoustic" | "indie" => {
            let raw = super::youtube::search_youtube(&format!(
                "acoustic indie pop songs {} official audio",
                year
            ))
            .await?;
            filter_song_search_results(raw)
        }
        _ => {
            let raw = super::youtube::search_youtube(&format!(
                "top trending hits {} official audio",
                year
            ))
            .await?;
            filter_song_search_results(raw)
        }
    };

    if !results.is_empty() {
        if let Ok(mut guard) = cache.lock() {
            guard.insert(cat, (Instant::now(), results.clone()));
        }
    }

    Ok(results)
}
