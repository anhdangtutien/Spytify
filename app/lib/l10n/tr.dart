/// Ngôn ngữ đang dùng, do `FerrumController.locale` cập nhật.
String spyLanguage = 'vi';

/// Chọn câu theo ngôn ngữ đang dùng.
String tr(String vi, String en) => spyLanguage == 'en' ? en : vi;
