//! Gu nhạc và album của người dùng, rút gọn còn vài dòng cho Vesper-07. Chỉ được gọi
//! khi người dùng đã cho phép, và không lấy gì từ bài trong máy hay bài SoundCloud.

use crate::library_db::{self, LibraryDb};
use crate::models::{TrackItem, TrackSource};
use crate::song_match::clean_artist;
use std::collections::HashMap;

const MAX_ARTISTS: usize = 8;
const MAX_ALBUMS: usize = 8;
/// Album được nhắc tên thì kèm chừng này bài đầu.
const MAX_ALBUM_TRACKS: usize = 15;

#[derive(Debug, Clone)]
pub struct VesperTasteDto {
    /// Nghệ sĩ hợp gu nhất trước.
    pub artists: Vec<String>,
    pub albums: Vec<VesperTasteAlbumDto>,
}

#[derive(Debug, Clone)]
pub struct VesperTasteAlbumDto {
    pub title: String,
    pub songs: u32,
    /// Chỉ có khi người dùng vừa nhắc tên album.
    pub tracks: Vec<TrackItem>,
}

/// Bài trong máy và bài SoundCloud là chuyện riêng, không gửi đi.
fn shareable(track: &TrackItem) -> bool {
    !matches!(track.source, TrackSource::Local | TrackSource::SoundCloud)
}

/// Tên album có đứng thành từ riêng trong lời nói không, để album "An" không khớp với "ban".
fn mentions(said: &str, name: &str) -> bool {
    let words = |text: &str| {
        let text = text.to_lowercase();
        let words: Vec<&str> = text.split(|c: char| !c.is_alphanumeric()).filter(|w| !w.is_empty()).collect();
        format!(" {} ", words.join(" "))
    };
    let name = words(name);
    name.trim().chars().count() > 1 && words(said).contains(&name)
}

/// `recent` là các bài tài khoản này vừa nghe, `said` là lời người dùng vừa nói.
pub fn taste(db: &LibraryDb, owner: &str, recent: &[TrackItem], said: &str) -> Result<VesperTasteDto, String> {
    // Thích một bài nói lên gu rõ hơn xếp nó vào album, và rõ hơn một lượt nghe.
    let mut scores: HashMap<String, (u32, usize, String)> = HashMap::new();
    let mut count = |tracks: &[TrackItem], weight: u32| {
        for track in tracks.iter().filter(|t| shareable(t)) {
            let name = clean_artist(&track.artist);
            if name.is_empty() {
                continue;
            }
            let order = scores.len();
            scores.entry(name.to_lowercase()).or_insert((0, order, name)).0 += weight;
        }
    };
    count(&db.get_favorites(owner)?, 3);
    count(recent, 1);

    let mut albums = Vec::new();
    for album in db.album_list(owner)?.into_iter().filter(|a| !library_db::is_vesper_pin(&a.id)) {
        let mut tracks = db.album_get_tracks(&album.id)?;
        tracks.retain(shareable);
        if tracks.is_empty() {
            continue;
        }
        count(&tracks, 2);
        let songs = tracks.len() as u32;
        let named = mentions(said, &album.name);
        tracks.truncate(if named { MAX_ALBUM_TRACKS } else { 0 });
        albums.push((named, VesperTasteAlbumDto { title: album.name, songs, tracks }));
    }
    // Album vừa được nhắc phải có mặt dù người dùng có rất nhiều album.
    albums.sort_by_key(|(named, _)| !named);
    albums.truncate(MAX_ALBUMS);

    let mut artists: Vec<_> = scores.into_values().collect();
    artists.sort_by_key(|(score, order, _)| (std::cmp::Reverse(*score), *order));
    artists.truncate(MAX_ARTISTS);
    Ok(VesperTasteDto {
        artists: artists.into_iter().map(|(_, _, name)| name).collect(),
        albums: albums.into_iter().map(|(_, album)| album).collect(),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn track(id: &str, artist: &str, source: TrackSource) -> TrackItem {
        TrackItem {
            id: id.into(),
            title: format!("Bài {id}"),
            artist: artist.into(),
            album: String::new(),
            duration_secs: 200,
            path_or_url: id.into(),
            cover_art: None,
            source,
            file_size_bytes: None,
        }
    }

    #[test]
    fn taste_follows_likes_albums_and_plays_but_skips_private_songs() {
        let db = LibraryDb::open_in_memory().unwrap();
        let yt = |id: &str, artist: &str| track(id, artist, TrackSource::YouTube);
        db.toggle_favorite("me", &yt("1", "Vũ. - Topic")).unwrap();
        db.toggle_favorite("me", &track("2", "Riêng Tư", TrackSource::Local)).unwrap();
        db.toggle_favorite("other", &yt("3", "Người Khác")).unwrap();
        let chill = db.album_create("me", "Chill đêm").unwrap();
        db.album_add_track(&chill.id, &yt("4", "Đen")).unwrap();
        db.album_add_track(&chill.id, &track("5", "Kín", TrackSource::SoundCloud)).unwrap();
        let hidden = db.album_create("me", "Chỉ trong máy").unwrap();
        db.album_add_track(&hidden.id, &track("6", "Kín", TrackSource::Local)).unwrap();
        db.vesper_pin("me", "Ghim", &[yt("7", "Ghim")]).unwrap();

        let recent = [yt("8", "Mới Nghe"), track("9", "Kín", TrackSource::SoundCloud)];
        let found = taste(&db, "me", &recent, "gu mình sao").unwrap();
        assert_eq!(found.artists, ["Vũ.", "Đen", "Mới Nghe"]);
        assert_eq!(found.albums.len(), 1);
        assert_eq!((found.albums[0].title.as_str(), found.albums[0].songs), ("Chill đêm", 1));
        assert!(found.albums[0].tracks.is_empty());

        let named = taste(&db, "me", &[], "album CHILL ĐÊM, có gì?").unwrap();
        assert_eq!(named.albums[0].tracks.len(), 1);
        assert_eq!(named.albums[0].tracks[0].artist, "Đen");
    }

    #[test]
    fn a_named_album_is_never_cut() {
        let db = LibraryDb::open_in_memory().unwrap();
        for i in 0..12 {
            let album = db.album_create("me", &format!("Số {i}")).unwrap();
            db.album_add_track(&album.id, &track(&i.to_string(), "A", TrackSource::YouTube)).unwrap();
        }
        let found = taste(&db, "me", &[], "nghe số 0 đi").unwrap();
        assert_eq!((found.albums.len(), found.albums[0].title.as_str()), (MAX_ALBUMS, "Số 0"));
        assert!(!mentions("bạn ơi", "An") && !mentions("a", "a"));
    }
}
