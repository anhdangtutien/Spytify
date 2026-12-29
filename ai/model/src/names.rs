use unicode_normalization::{char::is_combining_mark, UnicodeNormalization};

/// Phần thường được thêm vào tên video, không thuộc tên bài.
const NOISE: [&str; 14] = [
    "official music video", "official lyric video", "official video", "official audio",
    "official mv", "music video", "lyric video", "lyrics video", "official", "lyrics", "lyric",
    "audio", "visualizer", "mv",
];
const FEATURING: [&str; 5] = [" feat.", " feat ", " ft.", " ft ", " featuring "];

/// Chữ thường, bỏ dấu, chỉ giữ chữ và số.
fn fold(text: &str) -> String {
    text.nfkd()
        .filter(|c| !is_combining_mark(*c))
        .flat_map(char::to_lowercase)
        .map(|c| if c == 'đ' { 'd' } else { c })
        .filter(|c| c.is_alphanumeric())
        .collect()
}

fn without_brackets(text: &str) -> String {
    let mut depth = 0usize;
    let mut out = String::with_capacity(text.len());
    for c in text.chars() {
        match c {
            '(' | '[' | '{' | '【' => depth += 1,
            ')' | ']' | '}' | '】' => depth = depth.saturating_sub(1),
            _ if depth == 0 => out.push(c),
            _ => {}
        }
    }
    // Cả tên nằm trong ngoặc thì giữ nguyên.
    if out.trim().is_empty() { text.to_string() } else { out }
}

fn cut_featuring(text: &str) -> &str {
    let end = FEATURING.iter().filter_map(|mark| text.find(mark)).min();
    &text[..end.unwrap_or(text.len())]
}

fn title_part(title: &str) -> String {
    let lower = without_brackets(&title.to_lowercase());
    let mut rest = cut_featuring(&lower).split('|').next().unwrap_or_default().trim();
    while let Some(shorter) = NOISE.iter().find_map(|noise| {
        let before = rest.strip_suffix(noise)?;
        // Phải đứng riêng thành từ, và không được nuốt hết tên bài.
        (before.ends_with([' ', '-']) && !before.trim().is_empty()).then_some(before)
    }) {
        rest = shorter.trim_end_matches([' ', '-', '–', '—']);
    }
    fold(rest)
}

/// Khóa của nghệ sĩ chính.
pub fn artist_key(artist: &str) -> String {
    let lower = artist.to_lowercase();
    let name = lower.trim();
    let name = name.strip_suffix("- topic").unwrap_or(name).trim();
    let name = name.strip_suffix("vevo").unwrap_or(name).trim();
    let name = name.strip_suffix("official").unwrap_or(name).trim();
    let main = cut_featuring(name)
        .split([',', '&', ';', '/'])
        .map(fold)
        .find(|part| !part.is_empty());
    main.unwrap_or_else(|| fold(name))
}

/// Khóa của một bài. Rỗng khi thiếu tên bài hoặc nghệ sĩ.
pub fn song_key(title: &str, artist: &str) -> String {
    let (title, artist) = (title_part(title), artist_key(artist));
    if title.is_empty() || artist.is_empty() {
        return String::new();
    }
    format!("{title}|{artist}")
}

/// Các khóa có thể đúng cho một bài trong app, chắc chắn nhất trước.
/// Tên trên YouTube hay có dạng "Nghệ sĩ - Tên bài" và kênh đăng không phải nghệ sĩ.
pub fn lookup_keys(title: &str, artist: &str) -> Vec<String> {
    let mut keys = Vec::new();
    let mut add = |key: String| {
        if !key.is_empty() && !keys.contains(&key) {
            keys.push(key);
        }
    };
    let dash = [" - ", " – ", " — "].iter().find_map(|dash| title.split_once(dash));
    if let Some((left, right)) = dash {
        add(song_key(right, left));
        add(song_key(right, artist));
        add(song_key(left, right));
        add(song_key(left, artist));
    }
    add(song_key(title, artist));
    keys
}

/// Có chữ chỉ tiếng Việt mới dùng. Bài Việt viết không dấu sẽ bị bỏ sót.
pub fn is_vietnamese(text: &str) -> bool {
    text.nfc().any(|c| matches!(c, 'ơ' | 'Ơ' | 'ư' | 'Ư' | '\u{1EA0}'..='\u{1EF9}'))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn uploads_of_one_song_share_a_key() {
        let key = song_key("Lạ Lùng", "Vũ.");
        assert_eq!(key, "lalung|vu");
        for (title, artist) in [
            ("Lạ Lùng (Official MV)", "Vũ. - Topic"),
            ("LẠ LÙNG Official Audio", "Vũ. Official"),
            ("La Lung ft. Ai Đó", "Vũ., Khác"),
        ] {
            assert_eq!(song_key(title, artist), key, "{title}");
        }
    }

    #[test]
    fn youtube_titles_are_split_into_artist_and_song() {
        let keys = lookup_keys("Vũ. - Lạ Lùng (Original)", "Kênh Nhạc Trẻ");
        assert_eq!(keys[0], song_key("Lạ Lùng", "Vũ."));
        let keys = lookup_keys("Lạ Lùng - Vũ.", "Kênh Nhạc Trẻ");
        assert!(keys.contains(&song_key("Lạ Lùng", "Vũ.")));
    }

    #[test]
    fn noise_words_never_eat_the_whole_title() {
        assert_eq!(song_key("Lyrics", "Ai"), "lyrics|ai");
        assert_eq!(song_key("Audio", "LSD"), "audio|lsd");
        assert_eq!(song_key("(Intro)", "Ai"), "intro|ai");
        assert_eq!(song_key("", "Ai"), "");
    }

    #[test]
    fn other_scripts_are_kept() {
        assert_eq!(song_key("真夜中のドア", "松原みき"), song_key("真夜中のドア", "松原みき - Topic"));
        assert!(!song_key("真夜中のドア", "松原みき").is_empty());
    }

    #[test]
    fn vietnamese_letters_are_recognised() {
        assert!(is_vietnamese("Chuyện Đôi Ta"));
        assert!(is_vietnamese("Mưa"));
        assert!(!is_vietnamese("Café del Mar"));
        assert!(!is_vietnamese("Đorđe Balašević"));
    }
}
