//! Kho 60.000 bài giả để thử máy chủ khi chưa có mô hình thật. Gợi ý từ kho này không có nghĩa.
//! cargo run --release -p spytify-ai-model --example fake_catalog -- /tmp/catalog.bin
use spytify_ai_model::{Catalog, Entry};

fn main() {
    let path = std::env::args().nth(1).expect("Thiếu đường dẫn file");
    let mut seed = 1u64;
    let mut random = || {
        seed ^= seed << 13;
        seed ^= seed >> 7;
        seed ^= seed << 17;
        (seed % 2000) as f32 / 1000.0 - 1.0
    };
    let entries = (0..60_000)
        .map(|i| Entry {
            title: format!("Bài {i}"),
            artist: format!("Ca sĩ {}", i / 3),
            plays: 60_000 - i,
            vector: (0..64).map(|_| random()).collect(),
        })
        .collect();
    std::fs::write(path, Catalog::build(entries, 64)).expect("Không ghi được file");
}
