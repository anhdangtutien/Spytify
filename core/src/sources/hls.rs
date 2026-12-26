//! Đọc nhạc phát theo kiểu HLS: một danh sách các đoạn nhỏ, nối lại là thành bài.

use crate::i18n::tr;
use crate::tr_format;
use reqwest::Url;
use std::time::Duration;

/// Nơi lấy dữ liệu của một bài trên mạng.
#[derive(Debug, Clone, PartialEq)]
pub enum OnlineAudio {
    File(String),
    /// Các đoạn cần tải lần lượt rồi nối lại.
    Parts(Vec<Part>),
}

#[derive(Debug, Clone, PartialEq)]
pub struct Part {
    url: Url,
    /// Chỉ lấy khúc này của file, gồm byte đầu và số byte.
    range: Option<(u64, u64)>,
}

/// Đọc "số byte@byte đầu". Không ghi byte đầu thì nối tiếp khúc trước.
fn parse_range(text: &str, next_start: u64) -> Option<(u64, u64)> {
    let (len, start) = match text.split_once('@') {
        Some((len, start)) => (len, start.trim().parse().ok()?),
        None => (text, next_start),
    };
    Some((start, len.trim().parse().ok()?))
}

fn quoted_attribute<'a>(line: &'a str, name: &str) -> Option<&'a str> {
    let (_, rest) = line.split_once(&format!("{name}=\""))?;
    rest.split('"').next()
}

fn resolve(base: &Url, uri: &str) -> Option<Url> {
    let mut url = base.join(uri).ok()?;
    // Chữ ký truy cập nằm trên link danh sách, đoạn nào không có thì dùng chung.
    if url.query().is_none() && url.host() == base.host() {
        url.set_query(base.query());
    }
    Some(url)
}

fn parse_playlist(text: &str, base: &Url) -> Result<Vec<Part>, String> {
    let mut parts: Vec<Part> = Vec::new();
    let mut range = None;
    let mut next_start = 0;
    for line in text.lines().map(str::trim) {
        if let Some(key) = line.strip_prefix("#EXT-X-KEY:") {
            if !key.contains("METHOD=NONE") {
                return Err(locked());
            }
        } else if let Some(map) = line.strip_prefix("#EXT-X-MAP:") {
            let part = quoted_attribute(map, "URI").and_then(|uri| resolve(base, uri)).map(|url| Part {
                url,
                range: quoted_attribute(map, "BYTERANGE").and_then(|text| parse_range(text, 0)),
            });
            // Danh sách có thể nhắc lại phần đầu, chỉ cần tải một lần.
            parts.extend(part.filter(|part| !parts.contains(part)));
        } else if let Some(text) = line.strip_prefix("#EXT-X-BYTERANGE:") {
            range = parse_range(text, next_start);
        } else if !line.is_empty() && !line.starts_with('#') {
            let Some(url) = resolve(base, line) else { continue };
            if let Some((start, len)) = range {
                next_start = start + len;
            }
            parts.push(Part { url, range: range.take() });
        }
    }
    if parts.is_empty() {
        return Err(tr("Danh sách phát của bài này bị trống", "This song's stream is empty").to_string());
    }
    Ok(parts)
}

/// Lỗi khi nguồn chỉ phát bài này trong ứng dụng của họ.
pub fn locked() -> String {
    tr(
        "Bài này bị khóa bản quyền ở nguồn gốc",
        "This song is copy-protected at its source",
    )
    .to_string()
}

pub async fn open_playlist(client: &reqwest::Client, url: &str) -> Result<Vec<Part>, String> {
    let response = client
        .get(url)
        .send()
        .await
        .and_then(reqwest::Response::error_for_status)
        .map_err(|e| e.to_string())?;
    let base = response.url().clone();
    parse_playlist(&response.text().await.map_err(|e| e.to_string())?, &base)
}

async fn try_fetch(client: &reqwest::Client, part: &Part) -> Result<Vec<u8>, String> {
    let mut request = client.get(part.url.clone());
    if let Some((start, len)) = part.range {
        request = request.header("Range", format!("bytes={start}-{}", (start + len).saturating_sub(1)));
    }
    let response = request.send().await.map_err(|e| e.to_string())?;
    let status = response.status();
    if !status.is_success() || (part.range.is_some() && status != reqwest::StatusCode::PARTIAL_CONTENT) {
        return Err(tr_format!("Máy chủ nhạc trả về HTTP {status}", "The music server returned HTTP {status}"));
    }
    response.bytes().await.map(|b| b.to_vec()).map_err(|e| e.to_string())
}

/// Tải một đoạn, mạng chập chờn thì thử lại vài lần.
pub async fn fetch_part(client: &reqwest::Client, part: &Part) -> Result<Vec<u8>, String> {
    let mut wait = 1;
    loop {
        match try_fetch(client, part).await {
            Err(_) if wait <= 4 => {
                tokio::time::sleep(Duration::from_secs(wait)).await;
                wait *= 2;
            }
            result => return result,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn parse(text: &str) -> Result<Vec<(String, Option<(u64, u64)>)>, String> {
        let base = Url::parse("https://cdn.test/song/playlist.m3u8?sig=abc").unwrap();
        Ok(parse_playlist(text, &base)?.into_iter().map(|p| (p.url.to_string(), p.range)).collect())
    }

    #[test]
    fn reads_the_header_then_every_part_in_order() {
        let parts = parse(
            "#EXTM3U\n#EXT-X-MAP:URI=\"init.mp4\"\n#EXTINF:9.9,\ndata0.m4s?sig=xyz\n#EXTINF:3,\nhttps://other.test/1.m4s\n#EXT-X-ENDLIST\n",
        );
        assert_eq!(
            parts.unwrap(),
            [
                ("https://cdn.test/song/init.mp4?sig=abc".to_string(), None),
                ("https://cdn.test/song/data0.m4s?sig=xyz".to_string(), None),
                ("https://other.test/1.m4s".to_string(), None),
            ]
        );
    }

    #[test]
    fn reads_parts_that_share_one_file() {
        let parts = parse(
            "#EXTM3U\n#EXT-X-MAP:URI=\"a.mp4\",BYTERANGE=\"700@0\"\n#EXT-X-BYTERANGE:100@700\na.mp4\n#EXT-X-BYTERANGE:50\na.mp4\n",
        );
        let ranges: Vec<_> = parts.unwrap().into_iter().map(|(_, range)| range).collect();
        assert_eq!(ranges, [Some((0, 700)), Some((700, 100)), Some((800, 50))]);
    }

    #[test]
    fn refuses_protected_and_empty_playlists() {
        assert_eq!(parse("#EXTM3U\n#EXT-X-KEY:METHOD=SAMPLE-AES,URI=\"skd://x\"\n1.m4s\n"), Err(locked()));
        assert!(parse("#EXTM3U\n#EXT-X-KEY:METHOD=NONE\n1.m4s\n").is_ok());
        assert!(parse("#EXTM3U\n").is_err());
    }
}
