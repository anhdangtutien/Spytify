//! File mô hình: vector 8 bit của từng bài kèm tên, đọc thẳng từ byte để máy chủ mở nhanh.

const MAGIC: &[u8; 8] = b"SPYAI\0\0\x01";
const HEADER: usize = 16;

pub struct Entry {
    pub title: String,
    pub artist: String,
    pub plays: u32,
    pub vector: Vec<f32>,
}

/// Bài được xếp theo lượt nghe giảm dần, nên số thứ tự nhỏ là bài phổ biến.
#[derive(Debug)]
pub struct Catalog {
    bytes: Vec<u8>,
    len: usize,
    dim: usize,
    plays: usize,
    artists: usize,
    songs: usize,
    offsets: usize,
    text: usize,
}

fn hash(key: &str) -> u64 {
    key.bytes().fold(0xcbf2_9ce4_8422_2325, |h, b| (h ^ u64::from(b)).wrapping_mul(0x0100_0000_01b3))
}

impl Catalog {
    pub fn build(mut entries: Vec<Entry>, dim: usize) -> Vec<u8> {
        entries.sort_by(|a, b| b.plays.cmp(&a.plays).then_with(|| a.title.cmp(&b.title)));
        let mut out = MAGIC.to_vec();
        out.extend((entries.len() as u32).to_le_bytes());
        out.extend((dim as u32).to_le_bytes());
        for entry in &entries {
            assert_eq!(entry.vector.len(), dim);
            out.extend(quantize(&entry.vector).iter().map(|v| *v as u8));
        }
        for entry in &entries {
            out.extend(entry.plays.to_le_bytes());
        }
        for entry in &entries {
            out.extend((hash(&crate::artist_key(&entry.artist)) as u32).to_le_bytes());
        }
        let mut songs: Vec<(u64, u32)> = entries
            .iter()
            .enumerate()
            .map(|(i, e)| (hash(&crate::song_key(&e.title, &e.artist)), i as u32))
            .collect();
        songs.sort_unstable();
        for (key, _) in &songs {
            out.extend(key.to_le_bytes());
        }
        for (_, index) in &songs {
            out.extend(index.to_le_bytes());
        }
        let mut text: Vec<u8> = Vec::new();
        out.extend(0u32.to_le_bytes());
        for entry in &entries {
            for part in [&entry.title, &entry.artist] {
                text.extend(part.as_bytes());
                out.extend((text.len() as u32).to_le_bytes());
            }
        }
        out.extend(text);
        out
    }

    pub fn open(bytes: Vec<u8>) -> Result<Self, String> {
        if bytes.len() < HEADER || &bytes[..8] != MAGIC {
            return Err("Không phải file mô hình Spytify".into());
        }
        let word = |at: usize| u32::from_le_bytes(bytes[at..at + 4].try_into().unwrap()) as usize;
        let (len, dim) = (word(8), word(12));
        let plays = HEADER + len.checked_mul(dim).ok_or("File mô hình hỏng")?;
        let artists = plays + len * 4;
        let songs = artists + len * 4;
        let offsets = songs + len * 12;
        let text = offsets + (len * 2 + 1) * 4;
        if bytes.len() < text || std::str::from_utf8(&bytes[text..]).is_err() {
            return Err("File mô hình hỏng".into());
        }
        let this = Self { bytes, len, dim, plays, artists, songs, offsets, text };
        let ends = (0..=len * 2).map(|i| this.word(offsets + i * 4) as usize);
        if !ends.clone().zip(ends.clone().skip(1)).all(|(a, b)| a <= b)
            || this.word(offsets + len * 8) as usize != this.bytes.len() - text
        {
            return Err("File mô hình hỏng".into());
        }
        Ok(this)
    }

    fn word(&self, at: usize) -> u32 {
        u32::from_le_bytes(self.bytes[at..at + 4].try_into().unwrap())
    }

    pub fn len(&self) -> usize {
        self.len
    }

    pub fn is_empty(&self) -> bool {
        self.len == 0
    }

    pub fn dim(&self) -> usize {
        self.dim
    }

    pub fn plays(&self, index: usize) -> u32 {
        self.word(self.plays + index * 4)
    }

    /// Mã nghệ sĩ chính, chỉ để so hai bài có cùng nghệ sĩ không.
    pub fn artist_id(&self, index: usize) -> u32 {
        self.word(self.artists + index * 4)
    }

    fn part(&self, slot: usize) -> &str {
        let at = self.offsets + slot * 4;
        let range = self.text + self.word(at) as usize..self.text + self.word(at + 4) as usize;
        std::str::from_utf8(&self.bytes[range]).unwrap_or_default()
    }

    pub fn title(&self, index: usize) -> &str {
        self.part(index * 2)
    }

    pub fn artist(&self, index: usize) -> &str {
        self.part(index * 2 + 1)
    }

    pub fn find(&self, title: &str, artist: &str) -> Option<usize> {
        crate::lookup_keys(title, artist).iter().find_map(|key| self.find_key(hash(key)))
    }

    fn find_key(&self, key: u64) -> Option<usize> {
        let at = |i: usize| {
            let start = self.songs + i * 8;
            u64::from_le_bytes(self.bytes[start..start + 8].try_into().unwrap())
        };
        let (mut low, mut high) = (0, self.len);
        while low < high {
            let middle = (low + high) / 2;
            if at(middle) < key { low = middle + 1 } else { high = middle }
        }
        (low < self.len && at(low) == key)
            .then(|| self.word(self.songs + self.len * 8 + low * 4) as usize)
    }

    /// Các bài phổ biến nhất của một nghệ sĩ.
    pub fn top_songs(&self, artist: &str, limit: usize) -> Vec<usize> {
        let key = crate::artist_key(artist);
        if key.is_empty() {
            return Vec::new();
        }
        let id = hash(&key) as u32;
        (0..self.len).filter(|i| self.artist_id(*i) == id).take(limit).collect()
    }

    pub(crate) fn vectors(&self) -> &[u8] {
        &self.bytes[HEADER..self.plays]
    }

    pub(crate) fn vector(&self, index: usize) -> &[u8] {
        &self.vectors()[index * self.dim..(index + 1) * self.dim]
    }
}

/// Đưa về độ dài 1 rồi nén mỗi số vào một byte.
pub(crate) fn quantize(vector: &[f32]) -> Vec<i8> {
    let length = vector.iter().map(|v| v * v).sum::<f32>().sqrt().max(1e-9);
    vector.iter().map(|v| (v / length * 127.0).round() as i8).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn entry(title: &str, artist: &str, plays: u32) -> Entry {
        Entry { title: title.into(), artist: artist.into(), plays, vector: vec![1.0, 0.0] }
    }

    #[test]
    fn a_saved_catalog_reads_back() {
        let bytes = Catalog::build(vec![entry("Ít Nghe", "B", 1), entry("Lạ Lùng", "Vũ.", 9)], 2);
        let catalog = Catalog::open(bytes).unwrap();
        assert_eq!((catalog.len(), catalog.title(0), catalog.artist(0)), (2, "Lạ Lùng", "Vũ."));
        assert_eq!(catalog.plays(1), 1);
        assert_eq!(catalog.find("Vũ. - Lạ Lùng (Official MV)", "Kênh khác"), Some(0));
        assert_eq!(catalog.find("Không Có", "Vũ."), None);
        assert_eq!(catalog.top_songs("Vũ. Official", 5), [0]);
    }

    #[test]
    fn broken_files_are_refused() {
        let good = Catalog::build(vec![entry("A", "B", 1)], 2);
        assert!(Catalog::open(Vec::new()).is_err());
        assert!(Catalog::open(good[..good.len() - 1].to_vec()).is_err());
        assert!(Catalog::open(b"khong phai file mo hinh dau".to_vec()).is_err());
    }
}
