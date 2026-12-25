/// Ngôn ngữ đang dùng, do `FerrumController.locale` cập nhật.
String spyLanguage = 'en';

/// Chọn câu theo ngôn ngữ đang dùng.
String tr(String vi, String en) => spyLanguage == 'en' ? en : vi;

/// Nhãn vai trò trong Spy Jam. Dữ liệu luôn lưu chủ máy chủ là 'CHỦ'.
String trRole(String role) {
  final label = role.trim().toUpperCase();
  return label == 'CHỦ' ? tr('CHỦ', 'OWNER') : label;
}
