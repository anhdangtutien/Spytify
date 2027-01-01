//! Bảng độ nổi tiếng của album và nghệ sĩ, đếm từ lượt nghe ListenBrainz (CC0).
//! File này có hai bản giống hệt nhau: `ai/model/src/fame.rs` (lúc dựng bảng) và
//! `core/src/fame.rs` (trong app). Sửa một bên thì chép sang bên kia, vì khóa phải khớp nhau.

use unicode_normalization::{char::is_combining_mark, UnicodeNormalization};

const MAGIC: &[u8; 8] = b"SPYFAME\x01";
const HEADER: usize = 20;
/// Phần đuôi trong ngoặc chỉ nói về bản phát hành, không thuộc tên album.
const EDITIONS: [&str; 8] =
    ["deluxe", "expanded", "edition", "remaster", "explicit", "anniversary", "bonus", "version"];

/// Chữ thường, bỏ dấu, chỉ giữ chữ và số.
fn fold(text: &str) -> String {
    text.nfkd()
        .filter(|c| !is_combining_mark(*c))
        .flat_map(char::to_lowercase)
        .map(|c| if c == 'đ' { 'd' } else { c })
        .filter(|c| c.is_alphanumeric())
        .collect()
}

/// "AM (Deluxe)" và "AM" là một album.
pub fn album_title_key(title: &str) -> String {
    let mut rest = title.trim();
    while let Some(open) = rest.rfind(['(', '[']).filter(|_| rest.ends_with([')', ']'])) {
        let tail = rest[open..].to_lowercase();
        if rest[..open].trim().is_empty() || !EDITIONS.iter().any(|word| tail.contains(word)) {
            break;
        }
        rest = rest[..open].trim_end();
    }
    fold(rest)
}

/// Tên bài bỏ phần trong ngoặc.
pub fn song_title_key(title: &str) -> String {
    let short = title.split(['(', '[']).next().unwrap_or_default();
    fold(if short.trim().is_empty() { title } else { short })
}

/// Trọn tên, dùng khi biết chắc chỉ có một nghệ sĩ: "Tyler, The Creator".
pub fn whole_artist_key(artist: &str) -> String {
    let lower = artist.trim().to_lowercase();
    let name = lower.strip_suffix(" - topic").unwrap_or(&lower);
    fold(name.strip_suffix("vevo").filter(|rest| !rest.is_empty()).unwrap_or(name))
}

/// Nghệ sĩ đứng đầu khi tên ghi nhiều người: "Obito, Shiki & RPT MCK".
pub fn first_artist_key(artist: &str) -> String {
    let lower = artist.to_lowercase();
    let end = [" feat. ", " feat ", " ft. ", " ft ", " featuring "].iter().filter_map(|m| lower.find(m)).min();
    let first = lower[..end.unwrap_or(lower.len())].split([',', '&', ';', '/']).find(|part| !fold(part).is_empty());
    whole_artist_key(first.unwrap_or(artist))
}

/// `None` khi tên không còn chữ hay số nào, ví dụ album "÷".
pub fn album_key(title_key: &str, artist_key: &str) -> Option<u64> {
    (!title_key.is_empty() && !artist_key.is_empty()).then(|| hash(&format!("{title_key}|{artist_key}")))
}

pub fn artist_key(artist_key: &str) -> Option<u64> {
    (!artist_key.is_empty()).then(|| hash(artist_key))
}

fn hash(key: &str) -> u64 {
    key.bytes().fold(0xcbf2_9ce4_8422_2325, |h, b| (h ^ u64::from(b)).wrapping_mul(0x0100_0000_01b3))
}

/// Khóa 64 bit xếp tăng dần, rồi tới từng cột số. Đọc thẳng từ byte, không chép vào bộ nhớ.
#[derive(Debug, Clone, Copy)]
pub struct Table<'a, const COLUMNS: usize> {
    bytes: &'a [u8],
    len: usize,
}

impl<'a, const COLUMNS: usize> Table<'a, COLUMNS> {
    /// `built` là ngày của lượt nghe mới nhất, dạng 20270101.
    pub fn build(built: u32, mut rows: Vec<(u64, [u32; COLUMNS])>) -> Vec<u8> {
        rows.sort_unstable();
        rows.dedup_by_key(|row| row.0);
        let mut out = MAGIC.to_vec();
        for number in [built, COLUMNS as u32, rows.len() as u32] {
            out.extend(number.to_le_bytes());
        }
        rows.iter().for_each(|(key, _)| out.extend(key.to_le_bytes()));
        for column in 0..COLUMNS {
            rows.iter().for_each(|(_, values)| out.extend(values[column].to_le_bytes()));
        }
        out
    }

    pub fn open(bytes: &'a [u8]) -> Option<Self> {
        if bytes.len() < HEADER || &bytes[..8] != MAGIC {
            return None;
        }
        let this = Self { bytes, len: 0 };
        let len = this.number(16) as usize;
        let size = len.checked_mul(8 + COLUMNS * 4)?.checked_add(HEADER)?;
        (this.number(12) as usize == COLUMNS && bytes.len() == size).then_some(Self { bytes, len })
    }

    fn number(&self, at: usize) -> u32 {
        u32::from_le_bytes(self.bytes[at..at + 4].try_into().unwrap())
    }

    pub fn built_year(&self) -> u32 {
        self.number(8) / 10_000
    }

    pub fn get(&self, key: u64) -> Option<[u32; COLUMNS]> {
        let at = |i: usize| {
            let start = HEADER + i * 8;
            u64::from_le_bytes(self.bytes[start..start + 8].try_into().unwrap())
        };
        let (mut low, mut high) = (0, self.len);
        while low < high {
            let middle = (low + high) / 2;
            if at(middle) < key { low = middle + 1 } else { high = middle }
        }
        let columns = HEADER + self.len * 8;
        (low < self.len && at(low) == key)
            .then(|| std::array::from_fn(|c| self.number(columns + (c * self.len + low) * 4)))
    }
}

/// Người nghe album, người nghe bài nổi nhất trong album, người nghe bài nổi nhất trùng tên album.
pub type Albums<'a> = Table<'a, 3>;
/// Số người nghe.
pub type Artists<'a> = Table<'a, 1>;

impl Albums<'_> {
    pub fn find(&self, title: &str, artist: &str) -> Option<[u32; 3]> {
        let title = album_title_key(title);
        [whole_artist_key(artist), first_artist_key(artist)]
            .iter()
            .find_map(|artist| self.get(album_key(&title, artist)?))
    }
}

impl Artists<'_> {
    pub fn listeners(&self, artist: &str) -> u32 {
        [whole_artist_key(artist), first_artist_key(artist)]
            .iter()
            .find_map(|artist| self.get(artist_key(artist)?))
            .map_or(0, |[listeners]| listeners)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names_written_differently_share_a_key() {
        for title in ["AM", "am", "AM (Deluxe)", "AM [Explicit] (Deluxe Edition)"] {
            assert_eq!(album_title_key(title), "am", "{title}");
        }
        assert_eq!(album_title_key("MTV Unplugged (Live)"), "mtvunpluggedlive");
        assert_eq!(album_title_key("(Deluxe)"), "deluxe");
        assert_eq!(album_title_key("Ai Cũng Phải Bắt Đầu Từ Đâu Đó"), "aicungphaibatdautudaudo");
        assert_eq!(song_title_key("LOVE. (feat. Zacari)"), "love");
        assert_eq!(whole_artist_key("Tyler, The Creator"), "tylerthecreator");
        assert_eq!(whole_artist_key("AdeleVEVO"), "adele");
        assert_eq!(first_artist_key("Obito, Shiki & RPT MCK"), "obito");
        assert_eq!(album_key(&album_title_key("÷"), "edsheeran"), None);
    }

    #[test]
    fn a_saved_table_reads_back() {
        let key = |title: &str, artist: &str| album_key(title, artist).unwrap();
        let bytes = Albums::build(20261227, vec![(key("am", "arcticmonkeys"), [378, 136, 4]), (key("gieo", "ngot"), [10, 5, 5])]);
        let table = Albums::open(&bytes).unwrap();
        assert_eq!(table.built_year(), 2026);
        assert_eq!(table.find("AM (Deluxe)", "Arctic Monkeys"), Some([378, 136, 4]));
        assert_eq!(table.find("Gieo", "Ngọt & Ai Đó"), Some([10, 5, 5]));
        assert_eq!(table.find("AM", "T-Chenxi"), None);
        assert!(Albums::open(&bytes[..bytes.len() - 1]).is_none());
        assert!(Artists::open(&bytes).is_none());
        assert!(Albums::open(b"hong").is_none());
    }
}
