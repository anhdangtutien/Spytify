/// Cách Vesper hiện trên Sóng: đứng ở góc màn hình, hoặc nằm gọn trong một thẻ.
enum VesperSpot { stand, card }

/// Kiểu vẽ Vesper. Chưa chọn thì là [mixed]: chibi trên Sóng, anime trong khung
/// trò chuyện.
enum VesperStyle {
  mixed,
  chibi,
  anime;

  bool get chibiOnWave => this != anime;
  bool get chibiInChat => this == chibi;
}
