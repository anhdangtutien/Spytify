//! Đồng bộ album của người dùng với tài khoản trên đám mây.
//!
//! Máy nhớ nội dung đám mây ở lần đồng bộ trước ([`Content`]), nhờ vậy biết mỗi
//! thay đổi đến từ bên nào: bài thêm hay bớt ở hai máy đều được giữ đúng.

use crate::backend_api::{
    attach_token_and_attestation, track_from_library_json, track_to_library_json,
};
use crate::cloud_auth::{
    library_owner, load_cloud_session_identity, refresh_access_token_if_possible,
};
use crate::env_config::api_origin;
use crate::i18n::tr;
use crate::library_db::{album_key, is_vesper_pin, LibraryDb, StoredAlbum, NO_OWNER, OTHER_OWNER};
use crate::models::{TrackItem, TrackSource};
use crate::tr_format;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::{BTreeSet, HashMap, HashSet};
use std::sync::OnceLock;
use std::time::Duration;

const PATH: &str = "/api/library";
// Giới hạn của `website/api/library.js`.
const MAX_TITLE: usize = 160;
const MAX_DESCRIPTION: usize = 500;
const MAX_TRACK_ID: usize = 160;
const MAX_TRACKS: usize = 1000;
const MAX_DELETES: usize = 100;
const MAX_ALBUMS_PER_PUSH: usize = 100;
/// Máy chủ nhận tối đa 1 MiB mỗi lần.
const MAX_PUSH_BYTES: usize = 800 * 1024;
/// Supabase trả về tối đa chừng này dòng, nên đủ số này là có thể còn thiếu.
const MAX_ROWS: usize = 1000;

#[derive(Debug, Default, PartialEq, Eq)]
pub struct AlbumSyncResult {
    pub pushed: u32,
    pub pulled: u32,
}

/// Phần của album được so giữa máy và đám mây.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
struct Content {
    title: String,
    description: String,
    tracks: BTreeSet<String>,
}

#[derive(Debug, Clone)]
struct CloudAlbum {
    id: String,
    title: String,
    description: String,
    created_at: String,
    tracks: Vec<TrackItem>,
}

impl CloudAlbum {
    /// `None` khi dòng dữ liệu hỏng, để không hiểu nhầm là album bị xóa hết bài.
    fn from_row(row: &Value) -> Option<Self> {
        let text = |key: &str| row[key].as_str().unwrap_or_default().trim();
        let tracks = row["tracks"]
            .as_array()?
            .iter()
            .filter_map(|raw| track_from_library_json(raw.get("track_json").unwrap_or(raw)))
            .filter(can_sync)
            .collect();
        Some(Self {
            id: row_id(row)?.to_string(),
            title: Some(text("title")).filter(|t| !t.is_empty()).unwrap_or("Album").to_string(),
            description: text("description").to_string(),
            created_at: text("created_at").to_string(),
            tracks,
        })
    }

    fn content(&self) -> Content {
        Content {
            title: clean_text(&self.title, MAX_TITLE),
            description: clean_text(&self.description, MAX_DESCRIPTION),
            tracks: self.tracks.iter().map(|t| t.id.clone()).collect(),
        }
    }
}

fn row_id(row: &Value) -> Option<&str> {
    row["id"].as_str().map(str::trim).filter(|id| !id.is_empty())
}

/// Album sẽ gửi đi, và nội dung đám mây có sau khi gửi xong.
struct Push {
    body: Value,
    bytes: usize,
    id: String,
    content: Content,
}

#[derive(Default)]
struct Plan {
    push: Vec<Push>,
    delete: Vec<String>,
    pulled: u32,
}

/// Cắt chuỗi giống máy chủ, vốn đếm theo UTF-16.
fn clean_text(raw: &str, max: usize) -> String {
    let mut left = max;
    raw.trim()
        .chars()
        .filter(|c| !matches!(c, '\0'..='\u{1f}' | '\u{7f}'))
        .take_while(|c| {
            let fits = c.len_utf16() <= left;
            left = left.saturating_sub(c.len_utf16());
            fits
        })
        .collect::<String>()
        .trim()
        .to_string()
}

/// Bài từ file trong máy chỉ nghe được trên máy đó nên ở lại máy.
fn can_sync(track: &TrackItem) -> bool {
    track.source != TrackSource::Local
        && !track.id.is_empty()
        && clean_text(&track.id, MAX_TRACK_ID) == track.id
}

fn to_push(album: &StoredAlbum) -> Push {
    let title = clean_text(&album.name, MAX_TITLE);
    let description = clean_text(&album.description, MAX_DESCRIPTION);
    let mut tracks = Vec::new();
    let mut ids = BTreeSet::new();
    let mut bytes = 1024 + title.len() + description.len();
    for track in album.tracks.iter().filter(|t| can_sync(t)).take(MAX_TRACKS) {
        let raw = track_to_library_json(track);
        bytes += raw.to_string().len() + 1;
        if bytes > MAX_PUSH_BYTES {
            break;
        }
        ids.insert(track.id.clone());
        tracks.push(raw);
    }
    Push {
        body: json!({
            "id": album.id,
            "title": title,
            "description": description,
            "tracks": tracks,
        }),
        bytes,
        id: album.id.clone(),
        content: Content { title, description, tracks: ids },
    }
}

/// Chọn giữa bản trên máy và bản đám mây: bên nào đổi so với `base` thì lấy bên
/// đó, cả hai cùng đổi thì giữ bản trên máy.
fn merge_text(local: &str, base: Option<&str>, cloud: &str, max: usize) -> String {
    let unchanged = match base {
        Some(base) => clean_text(local, max) == base,
        None => local.is_empty(),
    };
    if unchanged && clean_text(local, max) != cloud {
        cloud.to_string()
    } else {
        local.to_string()
    }
}

fn save_synced(db: &LibraryDb, id: &str, owner: &str, content: &Content) -> Result<(), String> {
    let synced = serde_json::to_string(content).map_err(|e| e.to_string())?;
    db.album_set_sync(id, owner, Some(&synced))
}

/// Ghép một album của đám mây vào máy. Trả về `true` nếu máy chưa có album này.
fn merge_album(db: &LibraryDb, owner: &str, cloud: &CloudAlbum) -> Result<bool, String> {
    let content = cloud.content();
    let local = db.album_stored(&cloud.id)?;
    let is_new = local.is_none();
    let mut had = HashSet::new();
    let mut base = None;
    if let Some(local) = local {
        base = local
            .synced
            .as_deref()
            .and_then(|raw| serde_json::from_str::<Content>(raw).ok());
        let name = merge_text(
            &local.name,
            base.as_ref().map(|b| b.title.as_str()),
            &content.title,
            MAX_TITLE,
        );
        let description = merge_text(
            &local.description,
            base.as_ref().map(|b| b.description.as_str()),
            &content.description,
            MAX_DESCRIPTION,
        );
        db.album_update(&cloud.id, &name, &description)?;
        had = local.tracks.into_iter().map(|t| t.id).collect();
    } else {
        db.album_insert_pulled(&cloud.id, &cloud.title, &cloud.created_at)?;
        db.album_update(&cloud.id, &cloud.title, &cloud.description)?;
    }
    let before = base.map(|b| b.tracks).unwrap_or_default();
    for id in before.difference(&content.tracks).filter(|id| had.contains(*id)) {
        db.album_remove_track(&cloud.id, id)?;
    }
    for track in &cloud.tracks {
        if !had.contains(&track.id) && !before.contains(&track.id) {
            db.album_add_track(&cloud.id, track)?;
        }
    }
    save_synced(db, &cloud.id, owner, &content)?;
    Ok(is_new)
}

/// Id do bản cũ đặt theo giờ. Bản cũ đặt id mới cho album kéo về rồi gửi ngược
/// lên, nên một album có thể thành nhiều dòng trùng tên.
fn is_old_id(id: &str) -> bool {
    id.strip_prefix("alb_")
        .is_some_and(|rest| !rest.is_empty() && rest.bytes().all(|b| b.is_ascii_digit()))
}

/// Gộp bản sao do bản cũ tạo ra: chỉ khi trùng tên và mọi bài của nó đều đã có
/// trong album kia, nên không mất bài nào. Hai album đã nằm sẵn trên máy thì để
/// nguyên, vì người dùng đang thấy cả hai.
fn drop_old_copies(
    db: &LibraryDb,
    owner: &str,
    cloud_ids: &HashSet<&str>,
    new_ids: &HashSet<&str>,
) -> Result<Vec<String>, String> {
    let mut albums = Vec::new();
    // Playlist ghim không nằm trong Thư viện, nên không thay được cho album ở đó.
    for summary in db.album_list(owner)?.into_iter().filter(|a| !is_vesper_pin(&a.id)) {
        albums.extend(db.album_stored(&summary.id)?);
    }
    albums.sort_by(|a, b| b.id.cmp(&a.id));
    let ids = |a: &StoredAlbum| -> BTreeSet<String> {
        a.tracks.iter().map(|t| t.id.clone()).collect()
    };
    let mut delete = Vec::new();
    let mut index = 0;
    while index < albums.len() {
        let copy = &albums[index];
        let tracks = ids(copy);
        let kept = albums.iter().find(|other| {
            let just_pulled =
                new_ids.contains(other.id.as_str()) || new_ids.contains(copy.id.as_str());
            if other.id == copy.id
                || !just_pulled
                || album_key(&other.name) != album_key(&copy.name)
            {
                return false;
            }
            let theirs = ids(other);
            tracks.is_subset(&theirs)
                && (tracks != theirs || other.id < copy.id || !is_old_id(&other.id))
        });
        let Some(kept) = kept.filter(|_| is_old_id(&copy.id)) else {
            index += 1;
            continue;
        };
        if kept.description.is_empty() && !copy.description.is_empty() {
            db.album_update(&kept.id, &kept.name, &copy.description)?;
        }
        // Bản vừa kéo về chỉ có bìa của bài đầu, còn bìa trên máy có thể do
        // người dùng chọn.
        if new_ids.contains(kept.id.as_str()) {
            if copy.cover_art.is_some() {
                db.album_set_cover(&kept.id, copy.cover_art.clone())?;
            }
            db.album_set_created_at(&kept.id, copy.created_at)?;
        }
        if cloud_ids.contains(copy.id.as_str()) {
            db.mark_album_removed(owner, &copy.id)?;
            delete.push(copy.id.clone());
        }
        db.album_drop(&copy.id)?;
        albums.remove(index);
        // Album giữ lại có thể vừa đổi mô tả.
        for album in &mut albums {
            if let Some(fresh) = db.album_stored(&album.id)? {
                *album = fresh;
            }
        }
    }
    Ok(delete)
}

/// Ghép danh sách của đám mây vào máy và tính những gì cần gửi lên. Mọi thay đổi
/// trên máy nằm trong một giao dịch.
fn merge(db: &LibraryDb, owner: &str, rows: &[Value]) -> Result<Plan, String> {
    let tx = db.begin()?;
    let mut plan = Plan::default();
    let removed = db.removed_albums(owner)?;
    let removed_names = db.take_removed_album_names()?;
    let row_ids: HashSet<&str> = rows.iter().filter_map(row_id).collect();
    let mut cloud = HashMap::new();
    let mut new_ids = HashSet::new();

    for row in rows {
        let Some(album) = CloudAlbum::from_row(row) else {
            continue;
        };
        let removed_by_name = is_old_id(&album.id)
            && removed_names.contains(&album_key(&album.title))
            && db.album_stored(&album.id)?.is_none();
        if removed_by_name {
            db.mark_album_removed(owner, &album.id)?;
        }
        if removed_by_name || removed.contains(&album.id) {
            plan.delete.push(album.id);
            continue;
        }
        if merge_album(db, owner, &album)? {
            plan.pulled += 1;
            new_ids.insert(row_id(row).unwrap_or_default());
        }
        cloud.insert(album.id.clone(), album.content());
    }

    // Album từng có trên đám mây mà nay không còn là đã bị xóa ở máy khác.
    if rows.len() < MAX_ROWS {
        for summary in db.album_list(owner)? {
            if row_ids.contains(summary.id.as_str()) {
                continue;
            }
            let Some(album) = db.album_stored(&summary.id)? else {
                continue;
            };
            let Some(synced) = album.synced.as_deref() else {
                continue;
            };
            let untouched = serde_json::from_str(synced).ok() == Some(to_push(&album).content)
                && album.tracks.iter().all(can_sync);
            if untouched {
                db.album_drop(&album.id)?;
            } else {
                db.album_set_sync(&album.id, owner, None)?;
            }
        }
    }

    plan.delete.extend(drop_old_copies(db, owner, &row_ids, &new_ids)?);

    for summary in db.album_list(owner)? {
        // Dòng hỏng trên đám mây thì để nguyên, không ghi đè.
        if row_ids.contains(summary.id.as_str()) && !cloud.contains_key(&summary.id) {
            continue;
        }
        let Some(album) = db.album_stored(&summary.id)? else {
            continue;
        };
        let push = to_push(&album);
        if cloud.get(&album.id) != Some(&push.content) {
            plan.push.push(push);
        }
    }
    tx.commit().map_err(|e| e.to_string())?;
    Ok(plan)
}

/// Ghi kết quả gửi. `accepted` là những album máy chủ nhận cho tài khoản này;
/// album chưa có chủ mà không được nhận thì thuộc về tài khoản khác.
fn finish_push(
    db: &LibraryDb,
    owner: &str,
    sent: &[Push],
    accepted: &HashSet<String>,
) -> Result<u32, String> {
    let tx = db.begin()?;
    let mut count = 0;
    for push in sent {
        // Người dùng có thể vừa xóa album trong lúc gửi.
        let Some(album) = db.album_stored(&push.id)? else {
            continue;
        };
        if accepted.contains(&push.id) {
            save_synced(db, &push.id, owner, &push.content)?;
            count += 1;
        } else if album.owner == NO_OWNER {
            db.album_set_sync(&push.id, OTHER_OWNER, None)?;
        }
    }
    tx.commit().map_err(|e| e.to_string())?;
    Ok(count)
}

fn split_pushes(pushes: Vec<Push>) -> Vec<Vec<Push>> {
    let mut chunks: Vec<Vec<Push>> = Vec::new();
    let mut bytes = 0;
    for push in pushes {
        match chunks.last_mut() {
            Some(chunk)
                if chunk.len() < MAX_ALBUMS_PER_PUSH && bytes + push.bytes <= MAX_PUSH_BYTES =>
            {
                bytes += push.bytes;
                chunk.push(push);
            }
            _ => {
                bytes = push.bytes;
                chunks.push(vec![push]);
            }
        }
    }
    chunks
}

/// Gọi máy chủ bằng đúng tài khoản `owner`. Người dùng đổi tài khoản giữa chừng
/// thì dừng, để nhạc không sang nhầm tài khoản.
pub(crate) async fn call_library(owner: &str, body: &Value) -> Result<(u16, Value), String> {
    static CLIENT: OnceLock<reqwest::Client> = OnceLock::new();
    let client = CLIENT.get_or_init(|| {
        reqwest::Client::builder()
            .timeout(Duration::from_secs(30))
            .build()
            .unwrap_or_default()
    });
    let mut refreshed = false;
    loop {
        let (token, user_id, email, _) = load_cloud_session_identity().ok_or_else(|| {
            tr("Cần đăng nhập tài khoản để đồng bộ Cloud.", "Sign in to sync with the Cloud.")
                .to_string()
        })?;
        if owner != user_id && !(user_id.is_empty() && owner == email) {
            return Err(tr("Tài khoản vừa thay đổi.", "The account just changed.").to_string());
        }
        let request = client.post(format!("{}{PATH}", api_origin())).json(body);
        let response = attach_token_and_attestation(request, Some(&token), "POST", PATH)
            .send()
            .await
            .map_err(|e| tr_format!("Lỗi kết nối Cloud: {e}", "Couldn't reach the Cloud: {e}"))?;
        let status = response.status().as_u16();
        if status == 401 && !refreshed && refresh_access_token_if_possible().await.is_some() {
            refreshed = true;
            continue;
        }
        return Ok((status, response.json().await.unwrap_or(Value::Null)));
    }
}

fn http_error(status: u16) -> String {
    tr_format!("Đồng bộ album trả về HTTP {status}", "Couldn't sync albums (HTTP {status})")
}

/// Album máy chủ đã nhận, hoặc lỗi nếu lần gửi hỏng.
fn accepted_ids(status: u16, response: &Value) -> Result<HashSet<String>, String> {
    // Máy chủ trả lỗi này khi mọi album trong lần gửi đều là của người khác.
    if status == 403 && response["error"] == "Cannot overwrite another user album" {
        return Ok(HashSet::new());
    }
    response["syncedIds"]
        .as_array()
        .filter(|_| status == 200)
        .map(|ids| ids.iter().filter_map(Value::as_str).map(str::to_string).collect())
        .ok_or_else(|| http_error(status))
}

pub async fn sync_albums() -> Result<AlbumSyncResult, String> {
    // Hai lần đồng bộ chạy chồng nhau sẽ gửi đè dữ liệu cũ.
    static RUNNING: tokio::sync::Mutex<()> = tokio::sync::Mutex::const_new(());
    let _running = RUNNING.lock().await;

    let owner = library_owner();
    let (status, pulled) = call_library(&owner, &json!({ "action": "pull_library" })).await?;
    // `albumsLoaded` sai nghĩa là máy chủ không đọc được album, không phải hết album.
    let rows = pulled["albums"]
        .as_array()
        .filter(|_| status == 200 && pulled["albumsLoaded"] == true)
        .ok_or_else(|| http_error(status))?;
    let plan = merge(&LibraryDb::open_default()?, &owner, rows)?;

    // Album đã xóa được nhớ trên máy, nên gửi hỏng thì lần sau gửi lại.
    for ids in plan.delete.chunks(MAX_DELETES) {
        call_library(&owner, &json!({ "action": "delete_albums", "albumIds": ids })).await?;
    }
    let mut result = AlbumSyncResult { pushed: 0, pulled: plan.pulled };
    for chunk in split_pushes(plan.push) {
        let albums: Vec<&Value> = chunk.iter().map(|p| &p.body).collect();
        let (status, response) =
            call_library(&owner, &json!({ "action": "sync_albums", "albums": albums })).await?;
        let accepted = accepted_ids(status, &response)?;
        result.pushed += finish_push(&LibraryDb::open_default()?, &owner, &chunk, &accepted)?;
    }
    Ok(result)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::BTreeMap;

    /// Đám mây giả, làm theo `website/api/library.js`.
    #[derive(Default)]
    struct Cloud(BTreeMap<String, (String, Value)>);

    impl Cloud {
        fn rows(&self, user: &str) -> Vec<Value> {
            self.0.values().filter(|(u, _)| u == user).map(|(_, row)| row.clone()).collect()
        }

        fn sync(&mut self, db: &LibraryDb, user: &str) -> Plan {
            let plan = merge(db, user, &self.rows(user)).unwrap();
            for id in &plan.delete {
                if self.0.get(id).is_some_and(|(u, _)| u == user) {
                    self.0.remove(id);
                }
            }
            let mut accepted = HashSet::new();
            for push in &plan.push {
                let row = self.0.entry(push.id.clone()).or_insert((user.into(), Value::Null));
                if row.0 == user {
                    row.1 = push.body.clone();
                    accepted.insert(push.id.clone());
                }
            }
            finish_push(db, user, &plan.push, &accepted).unwrap();
            plan
        }
    }

    fn track(id: &str) -> TrackItem {
        track_from_library_json(&json!({ "id": id, "cover_art": format!("{id}.jpg") })).unwrap()
    }

    fn album(db: &LibraryDb, owner: &str, name: &str, tracks: &[&str]) -> String {
        let id = db.album_create(owner, name).unwrap().id;
        for t in tracks {
            db.album_add_track(&id, &track(t)).unwrap();
        }
        id
    }

    fn view(db: &LibraryDb, owner: &str) -> Vec<(String, Vec<String>)> {
        let mut out: Vec<_> = db
            .album_list(owner)
            .unwrap()
            .into_iter()
            .map(|a| {
                let tracks = db.album_get_tracks(&a.id).unwrap();
                (a.name, tracks.into_iter().map(|t| t.id).collect())
            })
            .collect();
        out.sort();
        out
    }

    fn is(name: &str, tracks: &[&str]) -> (String, Vec<String>) {
        (name.into(), tracks.iter().map(|t| t.to_string()).collect())
    }

    fn device() -> LibraryDb {
        LibraryDb::open_in_memory().unwrap()
    }

    #[test]
    fn albums_follow_the_account_to_another_device() {
        let (mut cloud, a, b) = (Cloud::default(), device(), device());
        let id = album(&a, "me", "Đêm", &["1", "2"]);
        a.album_update(&id, "Đêm", "Nghe khuya").unwrap();
        cloud.sync(&a, "me");
        assert_eq!(cloud.sync(&b, "me").pulled, 1);
        assert_eq!(view(&b, "me"), [is("Đêm", &["1", "2"])]);
        let pulled = &b.album_list("me").unwrap()[0];
        assert_eq!((pulled.id.as_str(), pulled.description.as_str()), (id.as_str(), "Nghe khuya"));

        // Hai máy cùng sửa: giữ đủ thay đổi của cả hai.
        a.album_add_track(&id, &track("3")).unwrap();
        a.album_remove_track(&id, "1").unwrap();
        b.album_add_track(&id, &track("4")).unwrap();
        b.album_update(&id, "Khuya", "Nghe khuya").unwrap();
        for db in [&a, &b, &a] {
            cloud.sync(db, "me");
        }
        for db in [&a, &b] {
            let plan = cloud.sync(db, "me");
            assert!(plan.push.is_empty() && plan.delete.is_empty());
            let (name, mut tracks) = view(db, "me").remove(0);
            tracks.sort();
            assert_eq!((name, tracks), is("Khuya", &["2", "3", "4"]));
        }

        a.album_delete("me", &id).unwrap();
        cloud.sync(&a, "me");
        cloud.sync(&b, "me");
        assert!(cloud.0.is_empty() && view(&a, "me").is_empty() && view(&b, "me").is_empty());
    }

    fn pins(db: &LibraryDb, owner: &str) -> Vec<(String, Vec<String>)> {
        let pins = db.vesper_pins(owner).unwrap();
        pins.into_iter()
            .map(|p| (p.title, p.tracks.into_iter().map(|t| t.id).collect()))
            .collect()
    }

    #[test]
    fn vesper_pins_follow_the_account() {
        let (mut cloud, a, b) = (Cloud::default(), device(), device());
        a.vesper_pin("me", "Đêm", &[track("2"), track("1")]).unwrap();
        a.vesper_pin("me", "Mưa", &[track("3")]).unwrap();
        cloud.sync(&a, "me");
        cloud.sync(&b, "me");
        assert!(pins(&b, "me").contains(&is("Đêm", &["2", "1"])));
        assert_eq!(pins(&b, "me").len(), 2);
        assert!(pins(&b, "other").is_empty());

        // Ghim lại cùng tên thì thay bản cũ, bỏ ghim ở máy này thì máy kia cũng bỏ.
        b.vesper_pin("me", "Đêm", &[track("4")]).unwrap();
        b.vesper_unpin("me", "Mưa").unwrap();
        cloud.sync(&b, "me");
        cloud.sync(&a, "me");
        assert_eq!(pins(&a, "me"), [is("Đêm", &["4"])]);
        assert_eq!(cloud.0.len(), 1);

        // Hai máy cùng ghim một tên khi mất mạng: hiện một bản, bỏ ghim là hết.
        a.vesper_pin("me", "Nắng", &[track("5")]).unwrap();
        b.vesper_pin("me", "Nắng", &[track("6")]).unwrap();
        for db in [&a, &b, &a] {
            cloud.sync(db, "me");
        }
        assert_eq!(pins(&a, "me").iter().filter(|p| p.0 == "Nắng").count(), 1);
        a.vesper_unpin("me", "Nắng").unwrap();
        cloud.sync(&a, "me");
        cloud.sync(&b, "me");
        assert_eq!(pins(&b, "me"), [is("Đêm", &["4"])]);
    }

    #[test]
    fn a_pulled_pin_never_replaces_a_library_album() {
        let (mut cloud, a, b) = (Cloud::default(), device(), device());
        a.vesper_pin("me", "Đêm", &[track("1")]).unwrap();
        cloud.sync(&a, "me");
        // Album cùng tên, cùng bài do bản cũ của app tạo trên máy kia.
        b.album_insert_pulled("alb_123", "Đêm", "").unwrap();
        b.album_add_track("alb_123", &track("1")).unwrap();
        cloud.sync(&b, "me");
        assert!(b.album_stored("alb_123").unwrap().is_some());
        assert_eq!(pins(&b, "me"), [is("Đêm", &["1"])]);
    }

    #[test]
    fn accounts_sharing_a_device_keep_their_own_albums() {
        let (mut cloud, db) = (Cloud::default(), device());
        album(&db, "a", "Của A", &["1"]);
        cloud.sync(&db, "a");
        let mine = album(&db, "b", "Của B", &["2"]);
        cloud.sync(&db, "b");
        assert_eq!(view(&db, "a"), [is("Của A", &["1"])]);
        assert_eq!(view(&db, "b"), [is("Của B", &["2"])]);
        assert!(view(&db, NO_OWNER).is_empty());
        assert_eq!(cloud.rows("a").len(), 1);

        db.album_delete("b", &mine).unwrap();
        cloud.sync(&db, "a");
        cloud.sync(&db, "b");
        assert_eq!(cloud.rows("a").len(), 1);
        assert!(cloud.rows("b").is_empty());
    }

    #[test]
    fn unclaimed_albums_go_to_the_account_that_already_has_them() {
        let (mut cloud, db) = (Cloud::default(), device());
        // Bản cũ đã gửi "A cũ" lên tài khoản a; "Mới" chưa gửi cho ai.
        let old = album(&db, NO_OWNER, "A cũ", &["1"]);
        cloud.0.insert(old.clone(), ("a".into(), json!({
            "id": old, "title": "A cũ", "description": "", "tracks": [{ "id": "1" }],
        })));
        album(&db, NO_OWNER, "Mới", &["2"]);
        assert_eq!(view(&db, "b").len(), 2);
        cloud.sync(&db, "b");
        assert_eq!(view(&db, "b"), [is("Mới", &["2"])]);
        assert!(view(&db, NO_OWNER).is_empty());
        cloud.sync(&db, "a");
        assert_eq!(view(&db, "a"), [is("A cũ", &["1"])]);
        assert_eq!(view(&db, "b"), [is("Mới", &["2"])]);
    }

    #[test]
    fn copies_made_by_old_versions_become_one_album() {
        let mut cloud = Cloud::default();
        for (id, title, tracks) in [
            ("alb_1", "Chill", vec!["1", "2"]),
            ("alb_2", "chill", vec!["1"]),
            ("alb_3", "Chill", vec!["1", "2"]),
            ("alb_4", "Chill", vec!["9"]),
        ] {
            let tracks: Vec<Value> = tracks.iter().map(|t| json!({ "id": t })).collect();
            let row = json!({ "id": id, "title": title, "tracks": tracks });
            cloud.0.insert(id.into(), ("me".into(), row));
        }
        let db = device();
        // Album người dùng cố ý tạo trùng tên thì để nguyên, kể cả khi còn trống.
        album(&db, "me", "Chill", &[]);
        cloud.sync(&db, "me");
        let expected = [is("Chill", &[]), is("Chill", &["1", "2"]), is("Chill", &["9"])];
        assert_eq!(view(&db, "me"), expected);
        assert_eq!(cloud.rows("me").len(), 3);
        assert!(cloud.0.contains_key("alb_1"));
        cloud.sync(&db, "me");
        assert_eq!(view(&db, "me"), expected);
    }

    #[test]
    fn nothing_is_lost_when_the_cloud_row_is_gone_or_broken() {
        let (mut cloud, db) = (Cloud::default(), device());
        let edited = album(&db, "me", "Đã sửa", &["1"]);
        let with_file = album(&db, "me", "Có file", &["2"]);
        let file = TrackItem { source: TrackSource::Local, ..track("loc_x") };
        db.album_add_track(&with_file, &file).unwrap();
        let broken = album(&db, "me", "Hỏng", &["3"]);
        cloud.sync(&db, "me");
        assert!(!cloud.0[&with_file].1.to_string().contains("loc_x"));

        cloud.0.remove(&edited);
        cloud.0.remove(&with_file);
        cloud.0.get_mut(&broken).unwrap().1["tracks"] = Value::Null;
        db.album_add_track(&edited, &track("4")).unwrap();
        let plan = cloud.sync(&db, "me");
        assert_eq!(plan.push.len(), 2);
        assert_eq!(
            view(&db, "me"),
            [is("Có file", &["2", "loc_x"]), is("Hỏng", &["3"]), is("Đã sửa", &["1", "4"])]
        );
    }

    #[test]
    fn long_albums_keep_every_song() {
        let (mut cloud, db) = (Cloud::default(), device());
        let ids: Vec<String> = (0..MAX_TRACKS + 5).map(|i| format!("t{i}")).collect();
        let id = album(&db, "me", &"ê".repeat(200), &[]);
        let tx = db.begin().unwrap();
        for t in &ids {
            db.album_add_track(&id, &track(t)).unwrap();
        }
        tx.commit().unwrap();
        cloud.sync(&db, "me");
        assert!(cloud.sync(&db, "me").push.is_empty());
        assert_eq!(view(&db, "me"), [("ê".repeat(200), ids)]);
    }

    #[test]
    fn splits_pushes_and_reads_the_server_answer() {
        let push = |bytes| Push {
            body: Value::Null,
            bytes,
            id: String::new(),
            content: Content { title: String::new(), description: String::new(), tracks: BTreeSet::new() },
        };
        let sizes: Vec<_> = split_pushes(vec![push(MAX_PUSH_BYTES), push(10), push(20)])
            .iter()
            .map(Vec::len)
            .collect();
        assert_eq!(sizes, [1, 2]);

        assert!(accepted_ids(200, &json!({ "syncedIds": ["a"] })).unwrap().contains("a"));
        let foreign = json!({ "error": "Cannot overwrite another user album" });
        assert!(accepted_ids(403, &foreign).unwrap().is_empty());
        assert!(accepted_ids(403, &json!({ "error": "Bad signature" })).is_err());
        assert!(accepted_ids(200, &Value::Null).is_err());
    }

    #[test]
    fn sync_keeps_duplicate_title_tracks_across_devices() {
        let (mut cloud, a, b) = (Cloud::default(), device(), device());
        let id = a.album_create("me", "Trùng tên").unwrap().id;
        let same_1 = TrackItem {
            title: "Đêm nay".into(),
            artist: "Ca sĩ A".into(),
            ..track("yt_1")
        };
        let same_2 = TrackItem {
            title: "Đêm nay".into(),
            artist: "Ca sĩ A".into(),
            ..track("yt_2")
        };
        let third = TrackItem {
            title: "Bài mới".into(),
            artist: "Ca sĩ B".into(),
            ..track("yt_3")
        };

        // Máy A có 2 bài khác id nhưng cùng tên, cùng nghệ sĩ, cùng nguồn.
        a.album_add_track(&id, &same_1).unwrap();
        a.album_add_track(&id, &same_2).unwrap();
        // Người dùng tự thêm lại bài trùng tên thì báo đã có sẵn (false).
        assert!(!a.album_add_track_checked(&id, &same_2).unwrap());

        cloud.sync(&a, "me");
        cloud.sync(&b, "me");
        assert_eq!(view(&b, "me"), [is("Trùng tên", &["yt_1", "yt_2"])]);

        // Máy B thêm bài thứ 3 rồi đồng bộ ngược lại máy A: cả hai máy giữ đủ 3 bài.
        assert!(b.album_add_track_checked(&id, &third).unwrap());
        cloud.sync(&b, "me");
        cloud.sync(&a, "me");
        assert_eq!(view(&a, "me"), [is("Trùng tên", &["yt_1", "yt_2", "yt_3"])]);
        assert_eq!(view(&b, "me"), [is("Trùng tên", &["yt_1", "yt_2", "yt_3"])]);
    }
}
