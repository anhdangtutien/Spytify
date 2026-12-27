//! Luật nhận ra cùng một bài hát, dùng chung cho gợi ý, mix nghệ sĩ, bản không
//! lời và bản thay thế khi một nguồn hỏng.

use crate::lyrics::{clean_artist_name, compare_key};
use crate::models::{SearchResultItem, TrackItem};
use std::collections::HashSet;

/// Bài dài hơn mức này thường là bản lặp hoặc tuyển tập.
const MAX_SONG_SECS: u64 = 600;
/// Lời đồng bộ được căn theo bản gốc nên bản không lời chỉ được lệch chừng này.
const MAX_INSTRUMENTAL_GAP_SECS: u64 = 3;

/// Các kiểu bản dựng nghe khác hẳn bài gốc.
const ALTERED: [&str; 16] = [
    "live", "cover", "remix", "slowed", "sped", "nightcore", "reverb", "8d", "acoustic", "piano",
    "guitar", "mashup", "remake", "loop", "reaction", "tutorial",
];

/// Bản không khớp giọng gốc hoặc còn giai điệu hát mẫu, khó hát theo.
const HARD_TO_SING: [&str; 13] = [
    "violin", "sax", "saxophone", "tour", "orchestra", "orchestral", "epic", "lofi", "solo",
    "higher", "lower", "male", "female",
];
const HARD_TO_SING_PHRASES: [&str; 9] = [
    "lo-fi", "type beat", "part only", "tone nữ", "tone nam", "tôn nữ", "ton nữ", "hạ tone", "hạ tông",
];

/// Bản không nên đưa vào gợi ý. Bản live và acoustic thì vẫn nghe được.
const VARIANTS: [&str; 13] = [
    "cover", "slowed", "reverb", "sped", "nightcore", "8d", "instrumental", "karaoke", "kara",
    "remix", "mashup", "edit", "loop",
];

/// Từ mở đầu phần mô tả bản ghi, mọi thứ từ đó về sau không thuộc tên bài.
const RECORDING_WORDS: [&str; 16] = [
    "ft", "feat", "featuring", "official", "music", "video", "audio", "lyric", "lyrics", "mv",
    "visualizer", "hd", "4k", "hq", "live", "prod",
];

pub(crate) fn words(text: &str) -> Vec<String> {
    text.to_lowercase()
        .split(|c: char| !c.is_alphanumeric())
        .filter(|word| !word.is_empty())
        .map(str::to_string)
        .collect()
}

/// `title` là bản dựng khác mà `original` không phải.
pub(crate) fn is_altered(title: &str, original: &str) -> bool {
    let original = words(original);
    words(title)
        .iter()
        .any(|word| ALTERED.contains(&word.as_str()) && !original.contains(word))
}

/// Tách "A × B ft. C" thành từng nghệ sĩ.
pub(crate) fn artist_keys(artist: &str) -> Vec<String> {
    let mut text = format!(" {} ", artist.to_lowercase());
    for separator in ["×", ",", "&", ";", "/", " x ", " ft. ", " ft ", " feat. ", " feat ", " and "] {
        text = text.replace(separator, "\n");
    }
    let keys: Vec<String> = text.lines().map(compare_key).filter(|key| !key.is_empty()).collect();
    // Tên một chữ dễ khớp nhầm, chỉ dùng khi không còn tên nào khác.
    if keys.iter().any(|key| key.chars().count() >= 2) {
        keys.into_iter().filter(|key| key.chars().count() >= 2).collect()
    } else {
        keys
    }
}

/// Bỏ các ngoặc có nội dung thỏa `drop`.
fn remove_brackets(text: &str, drop: impl Fn(&str) -> bool) -> String {
    let mut out = String::with_capacity(text.len());
    let mut rest = text;
    while let Some(start) = rest.find(['(', '[']) {
        let close = if rest[start..].starts_with('(') { ')' } else { ']' };
        let Some(len) = rest[start..].find(close) else {
            break;
        };
        let end = start + len + 1;
        out.push_str(&rest[..start]);
        out.push_str(if drop(&rest[start + 1..end - 1]) { " " } else { &rest[start..end] });
        rest = &rest[end..];
    }
    out.push_str(rest);
    out
}

/// Tách "Nghệ sĩ - Tên bài | Official" theo các dấu gạch đứng riêng.
fn title_parts(title: &str) -> Vec<String> {
    let mut parts = vec![String::new()];
    for word in title.split_whitespace() {
        if ["-", "–", "—", "|"].contains(&word) {
            parts.push(String::new());
        } else if let Some(part) = parts.last_mut() {
            if !part.is_empty() {
                part.push(' ');
            }
            part.push_str(word);
        }
    }
    parts.retain(|part| !part.is_empty());
    parts
}

/// Chỉ giữ chữ Latin và số, cách nhau một khoảng trắng.
fn latin_key(text: &str) -> String {
    let kept: String = text
        .chars()
        .map(|c| match c {
            'a'..='z' | '0'..='9' | '\u{c0}'..='\u{24f}' | '\u{1e00}'..='\u{1eff}' => c,
            _ => ' ',
        })
        .collect();
    kept.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// Bỏ các chữ chỉ kênh như "Official Channel", "- Topic" khỏi tên nghệ sĩ.
pub fn clean_artist(raw: &str) -> String {
    let raw = raw.trim();
    let mut name = raw;
    if name.to_lowercase().ends_with("topic") {
        let before = name[..name.len() - "topic".len()].trim_end();
        name = before.strip_suffix('-').unwrap_or(name);
    }
    let mut out = String::new();
    let mut after_official = false;
    let boundary = |c: char| !(c.is_alphanumeric() || c == '_');
    for piece in name.split_inclusive(boundary) {
        let word = piece.trim_end_matches(boundary);
        let lower = word.to_lowercase();
        let noise = ["official", "vevo", "youtube", "channel", "music"].contains(&lower.as_str())
            || (after_official && ["video", "audio"].contains(&lower.as_str()));
        if noise {
            out.push(' ');
            out.push_str(&piece[word.len()..]);
        } else {
            out.push_str(piece);
        }
        if !word.is_empty() {
            after_official = lower == "official";
        }
    }
    let clean = out.split_whitespace().collect::<Vec<_>>().join(" ");
    let clean = clean
        .trim_matches(|c: char| "-–—·•,|".contains(c))
        .trim()
        .to_string();
    if clean.is_empty() {
        raw.to_string()
    } else {
        clean
    }
}

/// Khóa so tên bài, bỏ phần mô tả bản ghi như "(Official Video)".
pub fn title_key(title: &str) -> String {
    const RECORDING: [&str; 11] = [
        "official", "music", "lyric", "audio", "video", "mv", "hq", "hd", "4k", "live", "visualizer",
    ];
    latin_key(&remove_brackets(&title.to_lowercase(), |inner| {
        RECORDING.iter().any(|word| inner.starts_with(word))
    }))
}

/// Khóa chung cho mọi bản tải lên của một bài. Rỗng khi tên không có chữ Latin.
pub fn song_key(title: &str, artist: &str) -> String {
    let title = remove_brackets(&title.to_lowercase(), |_| true);
    let parts = title_parts(&title);
    let artist = clean_artist(artist).to_lowercase();
    let name = match parts.as_slice() {
        [] => String::new(),
        [only] => only.clone(),
        [first, rest @ ..] => {
            let last = &rest[rest.len() - 1];
            if !artist.is_empty() && first.contains(&artist) {
                rest.join(" ")
            } else if !artist.is_empty() && last.contains(&artist) {
                parts[..parts.len() - 1].join(" ")
            } else if first.chars().count() <= 28 && last.chars().count() >= 3 {
                rest.join(" ")
            } else {
                first.clone()
            }
        }
    };
    let mut kept = String::new();
    let boundary = |c: char| !(c.is_alphanumeric() || c == '_');
    for piece in name.split_inclusive(boundary) {
        let word = piece.trim_end_matches(boundary);
        if RECORDING_WORDS.contains(&word) {
            break;
        }
        kept.push_str(piece);
    }
    latin_key(&kept)
}

/// Tách "Nghệ sĩ - Tên bài" do kênh khác đăng thành nghệ sĩ thật và tên kênh.
pub fn artist_and_label(track: &TrackItem) -> (String, Option<String>) {
    let channel = clean_artist(&track.artist);
    let parts = title_parts(&track.title);
    if parts.len() >= 2 {
        let named = clean_artist(&parts[0]);
        if named.chars().count() <= 32 && named.to_lowercase() != channel.to_lowercase() {
            return (named, (!channel.is_empty()).then_some(channel));
        }
    }
    (channel, None)
}

/// Tuyển tập, bảng xếp hạng, video lặp hàng giờ: không phải một bài hát.
pub fn is_compilation(title: &str) -> bool {
    const SINGLE: [&str; 9] = [
        "playlist", "megamix", "compilation", "ranking", "reaction", "review", "nonstop", "medley", "hours",
    ];
    const PAIRS: [(&str, &str); 4] = [("my", "top"), ("best", "of"), ("full", "album"), ("hour", "loop")];
    let number = |word: &str| !word.is_empty() && word.bytes().all(|b| b.is_ascii_digit());
    let words = words(title);
    words.iter().any(|word| {
        SINGLE.contains(&word.as_str())
            || word.strip_prefix("top").is_some_and(number)
            || word.strip_suffix("hour").is_some_and(number)
    }) || words.windows(2).any(|pair| {
        let (a, b) = (pair[0].as_str(), pair[1].as_str());
        PAIRS.contains(&(a, b)) || (a == "top" && number(b)) || (number(a) && b == "hour")
    })
}

fn is_variant(title: &str) -> bool {
    words(title).iter().any(|word| VARIANTS.contains(&word.as_str()))
}

/// Gom bài gợi ý, bỏ bài trùng, bản dựng khác và chính bài gốc.
pub struct Suggestions {
    seed_key: String,
    seen_ids: HashSet<String>,
    seen_keys: HashSet<String>,
}

impl Suggestions {
    pub fn new(seed: &TrackItem, already: &[TrackItem]) -> Self {
        let mut this = Self {
            seed_key: song_key(&seed.title, &seed.artist),
            seen_ids: HashSet::new(),
            seen_keys: HashSet::new(),
        };
        for track in already.iter().chain([seed]) {
            this.remember(track, song_key(&track.title, &track.artist));
        }
        this
    }

    fn remember(&mut self, track: &TrackItem, key: String) {
        self.seen_ids.insert(track.id.clone());
        if !key.is_empty() {
            self.seen_keys.insert(key);
        }
    }

    pub fn pick(&mut self, from: impl IntoIterator<Item = TrackItem>, limit: usize) -> Vec<TrackItem> {
        let mut picked = Vec::new();
        for track in from {
            if picked.len() == limit {
                break;
            }
            if track.duration_secs > MAX_SONG_SECS || is_compilation(&track.title) || is_variant(&track.title) {
                continue;
            }
            let key = song_key(&track.title, &track.artist);
            let same_as_seed = !key.is_empty()
                && !self.seed_key.is_empty()
                && (key.contains(&self.seed_key) || self.seed_key.contains(&key));
            if same_as_seed || self.seen_ids.contains(&track.id) || self.seen_keys.contains(&key) {
                continue;
            }
            self.remember(&track, key);
            picked.push(track);
        }
        picked
    }
}

/// Bài hợp để đưa vào mix nghệ sĩ.
pub fn is_single_song(track: &TrackItem) -> bool {
    track.duration_secs <= MAX_SONG_SECS && !is_compilation(&track.title)
}

/// Kiểm tra bài hát có gắn mác bản không lời / instrumental / karaoke hay không.
pub fn is_instrumental_track(track: &TrackItem) -> bool {
    let title = track.title.to_lowercase();
    if is_karaoke_title(&title) || words(&title).iter().any(|w| w == "inst") {
        return true;
    }
    let album = track.album.to_lowercase();
    is_karaoke_title(&album)
}

/// Khóa bài gốc đã lược bỏ mác instrumental/karaoke để không trộn bản không lời trùng với bản có lời.
fn base_song_key(track: &TrackItem) -> String {
    let mut cleaned = remove_brackets(&track.title.to_lowercase(), |_| true);
    for phrase in ["backing track", "off vocal", "không lời", "khong loi"] {
        cleaned = cleaned.replace(phrase, " ");
    }
    let filtered_words: Vec<&str> = cleaned
        .split(|c: char| !(c.is_alphanumeric() || c == '\''))
        .filter(|w| {
            !w.is_empty()
                && !matches!(
                    *w,
                    "instrumental" | "karaoke" | "inst" | "beat" | "version" | "ver" | "official" | "audio" | "video" | "mv" | "lyric" | "lyrics"
                )
        })
        .collect();
    let stripped = filtered_words.join(" ");
    let key = song_key(&stripped, &track.artist);
    if !key.is_empty() {
        return key;
    }
    let fallback = latin_key(&stripped);
    if !fallback.is_empty() {
        fallback
    } else {
        stripped
    }
}

/// Nối danh sách, bỏ bài trùng và không trộn bản instrumental trùng với bản có lời (ưu tiên bản có lời).
pub fn merge_unique(
    tracks: impl IntoIterator<Item = TrackItem>,
    limit: usize,
) -> Vec<TrackItem> {
    let mut ids = HashSet::new();
    let mut titles = HashSet::new();
    // base_key -> (vị trí trong `out`, có phải bản instrumental không)
    let mut base_slots: std::collections::HashMap<String, (usize, bool)> =
        std::collections::HashMap::new();
    let mut out = Vec::new();
    for track in tracks {
        let title = title_key(&track.title);
        if (!track.id.is_empty() && ids.contains(&track.id))
            || (!title.is_empty() && titles.contains(&title))
        {
            continue;
        }
        let is_inst = is_instrumental_track(&track);
        let base = base_song_key(&track);
        if !base.is_empty() {
            if let Some(&(idx, existing_inst)) = base_slots.get(&base) {
                if !is_inst && existing_inst {
                    // Bản có lời xuất hiện sau -> thay thế bản instrumental để ưu tiên bản có lời.
                    if !track.id.is_empty() {
                        ids.insert(track.id.clone());
                    }
                    if !title.is_empty() {
                        titles.insert(title);
                    }
                    out[idx] = track;
                    base_slots.insert(base, (idx, false));
                } else if is_inst || existing_inst {
                    // Đã có bản có lời hoặc đã có bản instrumental cùng bài -> bỏ qua.
                    continue;
                }
                continue;
            }
        }
        if out.len() == limit {
            continue;
        }
        if !track.id.is_empty() {
            ids.insert(track.id.clone());
        }
        if !title.is_empty() {
            titles.insert(title);
        }
        let idx = out.len();
        if !base.is_empty() {
            base_slots.insert(base, (idx, is_inst));
        }
        out.push(track);
    }
    out
}

fn is_karaoke_title(lower: &str) -> bool {
    ["karaoke", "instrumental", "không lời", "backing track", "off vocal"]
        .iter()
        .any(|mark| lower.contains(mark))
        || words(lower).iter().any(|word| word == "beat")
}

fn is_hard_to_sing(lower: &str, original: &str) -> bool {
    let original_words = words(original);
    words(lower).iter().any(|word| {
        // "0.8x" là bản đổi nhịp.
        let speed = word
            .strip_suffix('x')
            .is_some_and(|n| !n.is_empty() && n.bytes().all(|b| b.is_ascii_digit()));
        (speed || HARD_TO_SING.contains(&word.as_str())) && !original_words.contains(word)
    }) || HARD_TO_SING_PHRASES
        .iter()
        .any(|phrase| lower.contains(phrase) && !original.contains(phrase))
        || (lower.contains("guide melody") && !lower.contains("no guide melody"))
}

/// Chọn bản không lời khớp nhất với bài, `None` nếu không có bản nào hát theo được.
pub fn pick_instrumental(
    candidates: &[SearchResultItem],
    title: &str,
    artist: &str,
    duration_secs: u64,
) -> Option<SearchResultItem> {
    if duration_secs == 0 {
        return None;
    }
    let artists = artist_keys(&clean_artist(&clean_artist_name(artist)));
    // Tên trên YouTube thường là "Nghệ sĩ - Tên bài (Official Video)".
    let wanted = title_parts(&remove_brackets(title, |_| true))
        .iter()
        .map(|part| compare_key(part))
        .find(|part| !part.is_empty() && !artists.contains(part))?;
    let original = title.to_lowercase();
    candidates
        .iter()
        .filter_map(|item| {
            let name = item.title.to_lowercase();
            let gap = item.duration_secs.abs_diff(duration_secs);
            let credits = compare_key(&format!("{name} {}", item.artist));
            let fits = gap <= MAX_INSTRUMENTAL_GAP_SECS
                && is_karaoke_title(&name)
                && !is_altered(&name, &original)
                && !is_hard_to_sing(&name, &original)
                && compare_key(&name).contains(&wanted)
                && artists.iter().any(|artist| credits.contains(artist));
            if !fits {
                return None;
            }
            let mut score = gap * 10;
            if !name.contains("instrumental") && !name.contains("beat gốc") {
                score += 5;
            }
            if name.contains("vocal") || name.contains("có bè") {
                score += 3;
            }
            Some((score, item))
        })
        .min_by_key(|(score, _)| *score)
        .map(|(_, item)| item.clone())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::TrackSource;

    fn found(secs: u64, title: &str, artist: &str) -> SearchResultItem {
        SearchResultItem {
            title: title.to_string(),
            artist: artist.to_string(),
            album: String::new(),
            duration_secs: secs,
            source: TrackSource::YouTube,
            url_or_id: title.to_string(),
            thumbnail: None,
        }
    }

    fn track(title: &str, artist: &str) -> TrackItem {
        found(200, title, artist).to_track_item()
    }

    // Khóa này nằm trong dữ liệu đã lưu của bản 0.0.2, đổi là mất dấu bài đã tải.
    #[test]
    fn saved_keys_stay_the_same() {
        assert_eq!(song_key("MONO - Chăm Hoa (Official MV)", "MONO"), "chăm hoa");
        assert_eq!(song_key("Chăm Hoa | MONO", "MONO Official"), "chăm hoa");
        assert_eq!(song_key("Daft Punk - Get Lucky ft. Pharrell", "Kênh"), "get lucky");
        assert_eq!(song_key("Do I Wanna Know?", "Arctic Monkeys"), "do i wanna know");
        assert_eq!(song_key("夜に駆ける", "YOASOBI"), "");
        assert_eq!(title_key("Golden (Official Lyric Video) [Remix]"), "golden remix");
        assert_eq!(title_key("Có Chắc Yêu Là Đây [MV]"), "có chắc yêu là đây");
    }

    #[test]
    fn artist_names_lose_channel_words() {
        assert_eq!(clean_artist("Sơn Tùng M-TP Official"), "Sơn Tùng M-TP");
        assert_eq!(clean_artist("Arctic Monkeys - Topic"), "Arctic Monkeys");
        assert_eq!(clean_artist("Lofi Girl Official Music Channel"), "Lofi Girl");
        assert_eq!(clean_artist("Official Video Kings"), "Kings");
        assert_eq!(clean_artist("Music"), "Music");
        assert_eq!(
            artist_and_label(&track("LONOWN - addiction", "Phonk Channel")),
            ("LONOWN".to_string(), Some("Phonk".to_string()))
        );
        assert_eq!(artist_and_label(&track("Golden", "HUNTR/X")), ("HUNTR/X".to_string(), None));
    }

    #[test]
    fn suggestions_skip_the_seed_repeats_and_other_versions() {
        let seed = track("MONO - Chăm Hoa", "MONO");
        let mut suggestions = Suggestions::new(&seed, &[track("Em Là", "MONO")]);
        let picked = suggestions.pick(
            [
                track("Chăm Hoa (Live)", "MONO"),
                track("Em Là (Official Video)", "MONO"),
                track("Waiting For You", "MONO"),
                track("Waiting For You (MV)", "MONO"),
                track("Quên Anh Đi Remix", "MONO"),
                track("Top 50 V-Pop", "Kênh"),
                track("1 Hour Lofi", "Kênh"),
                track("Quên Anh Đi", "MONO"),
            ],
            5,
        );
        let titles: Vec<_> = picked.iter().map(|t| t.title.as_str()).collect();
        assert_eq!(titles, ["Waiting For You", "Quên Anh Đi"]);
    }

    #[test]
    fn picks_an_instrumental_with_the_same_length_and_key() {
        let candidates = [
            found(262, "Addiction - LONOWN [Instrumental 0.8X Slowed]", ""),
            found(210, "Doja Cat - Addiction (Karaoke)", ""),
            found(209, "addiction", "LONOWN & Asenssia"),
            found(209, "LONOWN - addiction [Instrumental 1.2X]", ""),
            found(210, "LONOWN - addiction ft. Asenssia [INSTRUMENTAL]", ""),
        ];
        let picked = pick_instrumental(&candidates, "addiction", "LONOWN", 209).unwrap();
        assert_eq!(picked.title, candidates[4].title);
    }

    #[test]
    fn instrumentals_handle_messy_youtube_names() {
        let candidates = [
            found(251, "[ Karaoke ] Chúng Ta Của Tương Lai Hạ 1 Tone - Sơn Tùng MTP", ""),
            found(251, "(Guitar  Karaoke) Chúng Ta Của Tương Lai - Sơn Tùng M-TP", ""),
            found(251, "KARAOKE CHÚNG TA CỦA TƯƠNG LAI - SƠN TÙNG MTP (BEAT GỐC CÓ BÈ)", ""),
            found(313, "SƠN TÙNG M-TP | CHÚNG TA CỦA HIỆN TẠI | KARAOKE VERSION", ""),
        ];
        let picked = pick_instrumental(
            &candidates,
            "SƠN TÙNG M-TP | CHÚNG TA CỦA TƯƠNG LAI | OFFICIAL MUSIC VIDEO",
            "Sơn Tùng M-TP Official",
            250,
        );
        assert_eq!(picked.unwrap().title, candidates[2].title);
    }

    #[test]
    fn no_instrumental_when_only_other_lengths_or_songs_exist() {
        let candidates = [
            found(283, "Arctic Monkeys - Do I Wanna Know? (Karaoke Version)", ""),
            found(264, "Arctic Monkeys - Do I Wanna Know? (Piano Karaoke)", ""),
            found(264, "Arctic Monkeys - I Wanna Be Yours [Karaoke]", ""),
        ];
        let title = "Arctic Monkeys - Do I Wanna Know? (Live)";
        assert!(pick_instrumental(&candidates, title, "Official Arctic Monkeys", 263).is_none());
        assert!(pick_instrumental(&candidates, title, "Arctic Monkeys", 0).is_none());
    }

    #[test]
    fn merge_unique_never_mixes_instrumental_with_lyric_version() {
        let lyric_first = merge_unique(
            [
                track("505", "Arctic Monkeys"),
                track("505 (Instrumental)", "Arctic Monkeys"),
                track("R U Mine?", "Arctic Monkeys"),
            ],
            10,
        );
        let titles_a: Vec<_> = lyric_first.iter().map(|t| t.title.as_str()).collect();
        assert_eq!(titles_a, ["505", "R U Mine?"]);

        let inst_first = merge_unique(
            [
                track("505 (Instrumental)", "Arctic Monkeys"),
                track("R U Mine?", "Arctic Monkeys"),
                track("505", "Arctic Monkeys"),
            ],
            10,
        );
        let titles_b: Vec<_> = inst_first.iter().map(|t| t.title.as_str()).collect();
        assert_eq!(titles_b, ["505", "R U Mine?"]);

        // Bài instrumental không trùng bài có lời nào vẫn giữ nguyên.
        let distinct = merge_unique(
            [
                track("505 (Instrumental)", "Arctic Monkeys"),
                track("Do I Wanna Know?", "Arctic Monkeys"),
            ],
            10,
        );
        let titles_c: Vec<_> = distinct.iter().map(|t| t.title.as_str()).collect();
        assert_eq!(titles_c, ["505 (Instrumental)", "Do I Wanna Know?"]);
    }
}
