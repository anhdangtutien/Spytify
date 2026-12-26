import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';

/// Tình trạng phụ đề của video đang chiếu. Nút CC chỉ sáng khi có phụ đề thật.
enum CaptionState {
  off,
  loading,
  on,
  none,
  failed;

  String get tooltip => switch (this) {
    off => tr('Bật phụ đề (CC)', 'Turn captions on (CC)'),
    loading => tr('Đang tải phụ đề...', 'Loading captions...'),
    on => tr('Tắt phụ đề (CC)', 'Turn captions off (CC)'),
    none => tr('Video này không có phụ đề', 'This video has no captions'),
    failed => tr(
      'Không tải được phụ đề, bấm để thử lại',
      "Couldn't load the captions. Click to try again",
    ),
  };

  IconData get icon => switch (this) {
    on => Icons.closed_caption_rounded,
    none || failed => Icons.closed_caption_disabled_rounded,
    off || loading => Icons.closed_caption_off_rounded,
  };

  Color color(SpyPalette p) => switch (this) {
    on => p.accent,
    off => p.textPrimary,
    loading || none || failed => p.textMuted,
  };
}
