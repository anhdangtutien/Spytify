//! Phần dùng chung giữa máy huấn luyện và máy chủ: chuẩn hóa tên bài, file mô hình, chọn bài.
//! Hai bên phải dùng đúng một cách chuẩn hóa, nếu không bài của app sẽ không khớp với kho.

mod catalog;
mod names;
mod recommend;

pub use catalog::{Catalog, Entry};
pub use names::{artist_key, is_vietnamese, lookup_keys, song_key};
pub use recommend::{recommend, Pick, Query, Recommendation, Seed};
