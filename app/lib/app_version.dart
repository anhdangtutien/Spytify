/// Tên phiên bản người dùng nhìn thấy ở mọi nơi trong app.
const String kSpytifyVersionLabel = '0.0.2 beta';

/// Số tăng dần của bản build, không hiện ra ngoài.
///
/// Tag của bản phát hành là số này, còn tiêu đề theo [kSpytifyVersionLabel]. App
/// so nó với số trong tên file của bản phát hành mới nhất. Android, iPhone và bộ cài Windows không nhận số
/// thấp hơn bản trước, nên số này chỉ được tăng. Luôn trùng với `pubspec.yaml`
/// và `core/Cargo.toml`.
const String kSpytifyBuildVersion = '2.0.2';
