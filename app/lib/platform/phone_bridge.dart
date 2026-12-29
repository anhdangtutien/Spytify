import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';

/// Connects the player to the phone's lock screen, notification and audio
/// interruptions: `ios/Runner/AppDelegate.swift` and, on Android,
/// `MainActivity.kt` with `PlaybackService.kt`.
class PhoneBridge {
  static const MethodChannel _channel = MethodChannel('spytify/platform');

  static String _pushedKey = '';
  static double _pushedPosition = 0;
  static DateTime _pushedAt = DateTime.fromMillisecondsSinceEpoch(0);

  static void attach(FerrumController controller) {
    if (kIsWeb || !(Platform.isIOS || Platform.isAndroid)) return;
    _channel.setMethodCallHandler((call) async {
      final playing = controller.snapshot.isPlaying;
      switch (call.method) {
        case 'play':
          if (!playing) await controller.togglePause();
        case 'pause':
          if (playing) await controller.togglePause();
        case 'togglePause':
          await controller.togglePause();
        case 'next':
          await controller.nextTrack();
        case 'prev':
          await controller.prevTrack();
        case 'seek':
          final seconds = call.arguments;
          if (seconds is num) await controller.seekTo(seconds.round());
        case 'audioSessionChanged':
          await controller.refreshPlaybackSnapshot();
        case 'duck':
          final factor = call.arguments;
          await controller.setAudioDuckFactor(
            factor is num ? factor.toDouble() : 0.25,
          );
        case 'unduck':
          await controller.setAudioDuckFactor(null);
        case 'openLink':
          final link = call.arguments;
          if (link is String) unawaited(controller.openExternalLink(link));
      }
      return null;
    });
    controller.addListener(() => _pushNowPlaying(controller));
    unawaited(
      setMixWithOtherApps(
        controller.mixWithOtherApps,
        duck: controller.duckWithOtherApps,
      ),
    );
  }

  /// Cho phép nhạc tiếp tục phát song song khi người dùng mở ứng dụng khác
  /// (game, mạng xã hội, trình duyệt...) và tùy chọn tự động hạ nhỏ âm lượng
  /// (duck) khi có âm thanh từ ứng dụng khác.
  static Future<void> setMixWithOtherApps(
    bool enabled, {
    bool duck = false,
  }) async {
    if (kIsWeb || !(Platform.isIOS || Platform.isAndroid)) return;
    try {
      await _channel.invokeMethod<void>('setMixWithOtherApps', {
        'mix': enabled,
        'duck': duck,
      });
    } catch (_) {}
  }

  /// Link `spytify://` đã mở app. Android chờ gọi hàm này rồi mới gửi link.
  static Future<String?> takeLaunchLink() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('ready');
    } catch (_) {
      return null;
    }
  }

  /// Mở màn hình cài đặt hệ thống Android cho file `.apk` vừa tải về.
  static Future<String?> installApk(String apkPath) async {
    if (kIsWeb || !Platform.isAndroid) return null;
    return await _channel.invokeMethod<String>('installApk', apkPath);
  }

  static void _pushNowPlaying(FerrumController controller) {
    final s = controller.snapshot;
    final now = DateTime.now();
    final key =
        '${s.hasTrack}|${s.trackId}|${s.title}|${s.isPlaying}|'
        '${s.durationSec}|${s.coverArt}|${s.speed}';
    final elapsed = s.isPlaying
        ? now.difference(_pushedAt).inMilliseconds / 1000 * s.speed
        : 0.0;
    final drift = (s.positionSec - (_pushedPosition + elapsed)).abs();
    // The system advances the position itself; only push real changes and seeks.
    if (key == _pushedKey && drift < 2) return;
    _pushedKey = key;
    _pushedPosition = s.positionSec;
    _pushedAt = now;
    unawaited(
      _channel
          .invokeMethod<void>('nowPlaying', {
            'hasTrack': s.hasTrack,
            'title': s.title,
            'artist': s.artist,
            'album': s.source.isNotEmpty ? 'Spytify · ${s.source}' : 'Spytify',
            'duration': s.durationSec.toDouble(),
            'position': s.positionSec,
            'isPlaying': s.isPlaying,
            'speed': s.speed,
            'artwork': s.coverArt ?? '',
          })
          .catchError((Object _) {}),
    );
  }
}
