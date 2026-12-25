/// Kích thước dùng chung của khung app trên máy tính.
abstract final class ShellMetrics {
  /// Khoảng trống giữa các tấm kính và mép cửa sổ.
  static const double margin = 16;
  static const double topBarHeight = 52;
  static const double railWidth = 92;
  static const double panelWidth = 232;
  static const double playerHeight = 76;
  static const double idlePlayerHeight = 48;

  /// Khoảng từ mép dưới cửa sổ tới mép trên của trình phát.
  static double playerInset({required bool open}) =>
      (open ? playerHeight : idlePlayerHeight) + margin;
}
