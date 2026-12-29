//! Đọc lượt nghe từ file Parquet của ListenBrainz và cắt thành từng phiên nghe.

use parquet::file::reader::{FileReader, SerializedFileReader};
use parquet::record::RowAccessor;
use parquet::schema::types::Type;
use spytify_ai_model::{is_vietnamese, song_key};
use std::collections::{HashMap, HashSet};
use std::fs::File;
use std::path::Path;
use std::sync::Arc;

/// Nghỉ lâu hơn mức này thì tính là phiên nghe mới.
const SESSION_GAP_SECS: i64 = 30 * 60;
/// Phiên quá dài thường là máy mở nhạc cả ngày, cắt ra để không lấn át người khác.
const MAX_SESSION: usize = 200;

/// Băm 128-bit nhẹ để đếm sơ bộ lượt nghe ở lượt 1 mà không giữ hàng chục triệu chuỗi tên bài trong RAM.
pub fn song_hash(key: &str) -> u128 {
    let mut a: u64 = 0xcbf2_9ce4_8422_2325;
    let mut b: u64 = 0x8422_2325_cbf2_9ce4;
    for &byte in key.as_bytes() {
        a = (a ^ u64::from(byte)).wrapping_mul(0x0000_0100_0000_01b3);
        b = (b ^ u64::from(byte)).wrapping_mul(0x0000_0100_0000_01b5);
    }
    (u128::from(a) << 64) | u128::from(b)
}

fn for_each_parquet_row(
    path: &Path,
    mut visit: impl FnMut(u32, i64, &str, &str),
) -> Result<usize, Box<dyn std::error::Error>> {
    const WANTED: [&str; 4] = ["listened_at", "user_id", "artist_name", "recording_name"];
    let reader = SerializedFileReader::new(File::open(path)?)?;
    let root = reader.metadata().file_metadata().schema().clone();
    // Hàm đọc trả cột theo thứ tự trong file, nên ghi lại vị trí của từng cột cần dùng.
    let fields: Vec<Arc<Type>> =
        root.get_fields().iter().filter(|f| WANTED.contains(&f.name())).cloned().collect();
    let place = |name: &str| {
        fields.iter().position(|f| f.name() == name).ok_or(format!("Thiếu cột {name} trong {}", path.display()))
    };
    let [at, user, artist, title] = [place(WANTED[0])?, place(WANTED[1])?, place(WANTED[2])?, place(WANTED[3])?];
    let schema = Type::group_type_builder(root.name()).with_fields(fields).build()?;
    let mut count = 0;
    for row in reader.get_row_iter(Some(schema))? {
        let row = row?;
        let (Ok(title), Ok(artist)) = (row.get_string(title), row.get_string(artist)) else {
            continue;
        };
        let user = row.get_int(user).map(i64::from).or_else(|_| row.get_long(user))?;
        let at = row
            .get_timestamp_micros(at)
            .map(|v| v / 1_000_000)
            .or_else(|_| row.get_timestamp_millis(at).map(|v| v / 1000))
            .or_else(|_| row.get_long(at))?;
        visit(user as u32, at, title, artist);
        count += 1;
    }
    Ok(count)
}

/// Lượt 1: quét nhanh số lượt nghe sơ bộ theo hash và lấy mẫu thời điểm để chia tập thử.
pub fn scan_parquet(
    path: &Path,
    raw_counts: &mut HashMap<u128, u32>,
    vn_hashes: &mut HashSet<u128>,
    time_samples: &mut Vec<i64>,
    seen_rows: &mut usize,
) -> Result<usize, Box<dyn std::error::Error>> {
    for_each_parquet_row(path, |_user, at, title, artist| {
        let key = song_key(title, artist);
        if key.is_empty() {
            return;
        }
        let h = song_hash(&key);
        let c = raw_counts.entry(h).or_insert(0);
        *c = c.saturating_add(1);
        if *c == 1 && (is_vietnamese(title) || is_vietnamese(artist)) {
            vn_hashes.insert(h);
        }
        if *seen_rows % 1000 == 0 {
            time_samples.push(at);
        }
        *seen_rows += 1;
    })
}

#[derive(Default)]
pub struct Listens {
    pub songs: Vec<Song>,
    by_key: HashMap<String, u32>,
    /// (người nghe, thời điểm, bài)
    pub rows: Vec<(u32, i64, u32)>,
}

pub struct Song {
    pub title: String,
    pub artist: String,
}

pub struct Session {
    pub start: i64,
    pub songs: Vec<u32>,
}

impl Listens {
    pub fn add(&mut self, user: u32, at: i64, title: &str, artist: &str) {
        let key = song_key(title, artist);
        if key.is_empty() {
            return;
        }
        let next = self.songs.len() as u32;
        let song = *self.by_key.entry(key).or_insert(next);
        if song == next {
            self.songs.push(Song { title: title.trim().into(), artist: artist.trim().into() });
        }
        self.rows.push((user, at, song));
    }

    /// Lượt 2: chỉ nạp vào RAM các bài có thể đủ ngưỡng huấn luyện, và giữ đủ mọi bài từ `keep_all_from` trở đi để chấm điểm công bằng.
    pub fn read_parquet_filtered(
        &mut self,
        path: &Path,
        candidates: &HashSet<u128>,
        keep_all_from: i64,
    ) -> Result<usize, Box<dyn std::error::Error>> {
        let before = self.rows.len();
        for_each_parquet_row(path, |user, at, title, artist| {
            if at < keep_all_from {
                let key = song_key(title, artist);
                if key.is_empty() || !candidates.contains(&song_hash(&key)) {
                    return;
                }
            }
            self.add(user, at, title, artist);
        })?;
        Ok(self.rows.len() - before)
    }

    /// Xếp theo người nghe và thời gian, bỏ lượt trùng và bài lặp liên tiếp.
    pub fn sessions(&mut self) -> Vec<Session> {
        self.rows.sort_unstable();
        self.rows.dedup();
        let mut sessions: Vec<Session> = Vec::new();
        let mut last: Option<(u32, i64, u32)> = None;
        for &(user, at, song) in &self.rows {
            let continues = last.is_some_and(|(u, t, _)| u == user && at - t <= SESSION_GAP_SECS);
            match sessions.last_mut() {
                Some(session) if continues && session.songs.len() < MAX_SESSION => {
                    if last.is_none_or(|(_, _, s)| s != song) {
                        session.songs.push(song);
                    }
                }
                _ => sessions.push(Session { start: at, songs: vec![song] }),
            }
            last = Some((user, at, song));
        }
        sessions.retain(|s| s.songs.len() >= 2);
        sessions
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn listens_become_sessions() {
        let mut listens = Listens::default();
        for (user, at, title) in
            [(1, 0, "A"), (1, 200, "B"), (1, 400, "b"), (1, 9000, "C"), (1, 9200, "A"), (2, 9300, "A"), (2, 9400, "C")]
        {
            listens.add(user, at, title, "Nghệ sĩ");
        }
        listens.add(2, 9500, "", "Nghệ sĩ");
        let sessions = listens.sessions();
        let songs: Vec<_> = sessions.iter().map(|s| s.songs.clone()).collect();
        assert_eq!(songs, [vec![0, 1], vec![2, 0], vec![0, 2]]);
        assert_eq!(sessions[1].start, 9000);
    }
}
