/// Chỗ của Vesper: đứng ở góc mọi trang, hoặc thẻ gọn ở Sóng và nút tròn ở trang
/// khác.
enum VesperSpot { stand, card }

/// Kiểu vẽ Vesper. Chưa chọn thì là [mixed]: chibi ngoài trang, anime trong
/// khung trò chuyện.
enum VesperStyle {
  mixed,
  chibi,
  anime;

  bool get chibiOnWave => this != anime;
  bool get chibiInChat => this == chibi;
}
