/// Tên phiên bản người dùng nhìn thấy ở mọi nơi trong app.
const String kSpytifyVersionLabel = '0.0.1 beta';

/// Số tăng dần của bản build, không hiện ra ngoài.
///
/// App so số này với số trong tên file của bản phát hành mới nhất, vì tag chỉ
/// theo [kSpytifyVersionLabel]. Android, iPhone và bộ cài Windows không nhận số
/// thấp hơn bản trước, nên số này chỉ được tăng. Luôn trùng với `pubspec.yaml`
/// và `core/Cargo.toml`.
const String kSpytifyBuildVersion = '2.0.1';
