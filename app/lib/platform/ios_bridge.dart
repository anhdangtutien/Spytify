import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';

/// Connects the player to the iOS lock screen / Control Center and to audio
/// interruptions reported by `ios/Runner/AppDelegate.swift`.
class IosBridge {
  static const MethodChannel _channel = MethodChannel('spytify/platform');

  static String _pushedKey = '';
  static double _pushedPosition = 0;
  static DateTime _pushedAt = DateTime.fromMillisecondsSinceEpoch(0);

  static void attach(FerrumController controller) {
    if (kIsWeb || !Platform.isIOS) return;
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
      }
      return null;
    });
    controller.addListener(() => _pushNowPlaying(controller));
  }

  static void _pushNowPlaying(FerrumController controller) {
    final s = controller.snapshot;
    final now = DateTime.now();
    final key =
        '${s.hasTrack}|${s.trackId}|${s.title}|${s.isPlaying}|'
        '${s.durationSec}|${s.coverArt}';
    final elapsed = s.isPlaying
        ? now.difference(_pushedAt).inMilliseconds / 1000
        : 0.0;
    final drift = (s.positionSec - (_pushedPosition + elapsed)).abs();
    // iOS advances the position itself; only push real changes and seeks.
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
            'duration': s.durationSec.toDouble(),
            'position': s.positionSec,
            'isPlaying': s.isPlaying,
            'artwork': s.coverArt ?? '',
          })
          .catchError((Object _) {}),
    );
  }
}
