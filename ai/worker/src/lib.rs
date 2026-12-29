//! Worker này không có địa chỉ công khai. Chỉ Worker của trang web gọi được, qua service binding,
//! sau khi đã kiểm tra đăng nhập và quyền dùng thử. Xem `website/api/ai.js`.

mod vesper;

use serde::Deserialize;
use serde_json::{json, Value};
use spytify_ai_model::{recommend, Catalog, Query, Seed};
use std::cell::RefCell;
use std::rc::Rc;
use vesper::{Message, Song};
use worker::{event, Context, Env, Method, Request, Response, Result};

const MODEL: &str = "@cf/google/gemma-4-26b-a4b-it";
const MAX_SONGS_SENT: usize = 50;

#[derive(Deserialize)]
struct RecommendBody {
    /// Bài mới nghe nhất trước.
    seeds: Vec<Song>,
    #[serde(default)]
    exclude: Vec<Song>,
    #[serde(default)]
    limit: Option<usize>,
}

#[derive(Deserialize)]
struct ChatBody {
    messages: Vec<Message>,
    /// Bài vừa nghe, chỉ dùng để khỏi đưa lại vào album. Không gửi cho mô hình ngôn ngữ.
    #[serde(default)]
    recent: Vec<Song>,
}

thread_local! {
    /// Giữ kho bài trong bộ nhớ giữa các lượt gọi.
    static CATALOG: RefCell<Option<Rc<Catalog>>> = const { RefCell::new(None) };
}

async fn catalog(env: &Env) -> Result<Rc<Catalog>> {
    if let Some(catalog) = CATALOG.with_borrow(Clone::clone) {
        return Ok(catalog);
    }
    let mut file = env.assets("ASSETS")?.fetch("https://assets/catalog.bin", None).await?;
    if file.status_code() != 200 {
        return Err("Thiếu catalog.bin".into());
    }
    let catalog = Rc::new(Catalog::open(file.bytes().await?)?);
    CATALOG.set(Some(catalog.clone()));
    Ok(catalog)
}

fn fail(status: u16, error: &str) -> Result<Response> {
    Ok(Response::from_json(&json!({ "ok": false, "error": error }))?.with_status(status))
}

fn as_seeds(songs: &[Song]) -> Vec<Seed<'_>> {
    songs.iter().take(MAX_SONGS_SENT).map(|s| Seed { title: &s.title, artist: &s.artist }).collect()
}

async fn suggest(env: &Env, body: RecommendBody) -> Result<Response> {
    let catalog = catalog(env).await?;
    let found = recommend(
        &catalog,
        &Query {
            seeds: &as_seeds(&body.seeds),
            exclude: &as_seeds(&body.exclude),
            limit: body.limit.unwrap_or(20).clamp(1, 50),
            per_artist: 2,
        },
    );
    let tracks: Vec<Song> = found.picks.iter().map(|p| vesper::song(&catalog, p.index)).collect();
    Response::from_json(&json!({ "ok": true, "matched": found.matched, "tracks": tracks }))
}

async fn chat(env: &Env, body: ChatBody) -> Result<Response> {
    let Some(request) = vesper::request(&body.messages) else {
        return fail(400, "Invalid messages");
    };
    let model = env.var("CHAT_MODEL").map(|v| v.to_string()).unwrap_or_else(|_| MODEL.into());
    let output: Value = env.ai("AI")?.run(model, request).await?;
    let plan = vesper::answer_text(&output).and_then(|text| vesper::read_plan(&text));
    let Some(plan) = plan else {
        return fail(502, "Unreadable model answer");
    };
    let album = match &plan.album {
        Some(album) => vesper::build_album(&*catalog(env).await?, album, &body.recent),
        None => None,
    };
    // Có ý định làm album nhưng kho không có bài nào hợp: để app nói rõ thay vì im lặng.
    let no_match = plan.album.is_some() && album.is_none();
    Response::from_json(&json!({ "ok": true, "reply": plan.reply, "album": album, "noMatch": no_match }))
}

#[event(fetch)]
async fn fetch(mut request: Request, env: Env, _context: Context) -> Result<Response> {
    if request.method() != Method::Post {
        return fail(405, "Method Not Allowed");
    }
    let path = request.path();
    let text = request.text().await?;
    let done = match path.as_str() {
        "/recommend" => match serde_json::from_str(&text) {
            Ok(body) => suggest(&env, body).await,
            Err(_) => return fail(400, "Invalid JSON body"),
        },
        "/chat" => match serde_json::from_str(&text) {
            Ok(body) => chat(&env, body).await,
            Err(_) => return fail(400, "Invalid JSON body"),
        },
        _ => return fail(404, "Not found"),
    };
    done.or_else(|error| {
        // Không ghi nội dung trò chuyện vào log.
        worker::console_error!("{path}: {error}");
        fail(503, "AI is unavailable")
    })
}
