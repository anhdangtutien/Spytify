import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';

/// Xem video trong trình duyệt, cho máy không có trình duyệt nhúng.
///
/// Nhạc trong app được tạm dừng để không nghe hai tiếng cùng lúc.
Future<void> openVideoInBrowser(
  FerrumController controller,
  String videoId, {
  int startSec = 0,
}) async {
  if (controller.snapshot.isPlaying) await controller.togglePause();
  await Win32Bridge.openExternalUrl(
    'https://www.youtube.com/watch?v=$videoId'
    '${startSec > 0 ? '&t=${startSec}s' : ''}',
  );
}
