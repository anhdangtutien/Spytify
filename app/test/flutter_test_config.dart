import 'dart:async';
import 'dart:io';

import 'package:spytify_ferrum/platform/win32_bridge.dart';

/// `SPYTIFY_WINDOW_FRAME=true|false flutter test` chạy cả bộ test với thanh tiêu
/// đề do app tự vẽ (như Windows) hoặc khung của hệ điều hành (macOS, Linux).
/// Không đặt biến thì theo máy đang chạy.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final frame = bool.tryParse(
    Platform.environment['SPYTIFY_WINDOW_FRAME'] ?? '',
  );
  if (frame != null) Win32Bridge.drawsWindowFrame = frame;
  await testMain();
}
