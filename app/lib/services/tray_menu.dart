import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/src/rust/api.dart' as rust;
import 'package:spytify_ferrum/src/rust/tray_menu.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';

/// Menu của biểu tượng ở khay hệ thống. Lõi Rust vẽ và nhận thao tác, lớp này
/// gửi trạng thái của app sang và làm theo mục được bấm.
class TrayMenu {
  TrayMenu(this._controller);

  static const int _coverSide = 256;

  final FerrumController _controller;
  StreamSubscription<TrayEventDto>? _events;
  TrayMenuStateDto? _sent;
  String? _coverKey;

  /// Trả về `false` khi phải dùng menu của Windows thay thế.
  Future<bool> open() async {
    if (!_controller.rustReady || !await rust.trayMenuAvailable()) return false;
    _close();
    final state = stateOf(_controller);
    _sent = state;
    _events = rust
        .trayMenuOpen(state: state)
        .listen(
          (event) => unawaited(handle(event)),
          onDone: _close,
          onError: (_) => _close(),
        );
    _controller.addListener(_sync);
    unawaited(_sendCover());
    return true;
  }

  void _close() {
    _controller.removeListener(_sync);
    unawaited(_events?.cancel());
    _events = null;
    _sent = null;
    _coverKey = null;
  }

  void _sync() {
    final state = stateOf(_controller);
    if (state == _sent) return;
    _sent = state;
    unawaited(rust.trayMenuUpdate(state: state));
    unawaited(_sendCover());
  }

  @visibleForTesting
  static TrayMenuStateDto stateOf(FerrumController c) {
    final p = c.palette;
    final snap = c.snapshot;
    return TrayMenuStateDto(
      palette: TrayPaletteDto(
        surface: p.dialogSurface.toARGB32(),
        border: p.borderStrong.toARGB32(),
        textPrimary: p.textPrimary.toARGB32(),
        textSecondary: p.textSecondary.toARGB32(),
        textMuted: p.textMuted.toARGB32(),
        accent: p.accent.toARGB32(),
        isLight: p.isLight,
      ),
      iconSet: c.iconSet.name,
      hasTrack: snap.hasTrack,
      title: snap.title,
      credit: c.nowPlayingCredit,
      isPlaying: snap.isPlaying,
      liked: c.isCurrentTrackFavorite,
      volume: snap.volume,
      miniPlayer: c.floatingMiniPlayer,
      sleepLabel: _sleepLabel(c),
      sleepOn: c.sleepMode != SleepTimerMode.off,
    );
  }

  static String _sleepLabel(FerrumController c) {
    final left = c.sleepEndsAt?.difference(DateTime.now()) ?? Duration.zero;
    // Làm tròn lên để vừa hẹn 30 phút thì hiện đúng 30.
    final minutes = (left.inSeconds / 60).ceil().clamp(1, 1440);
    return switch (c.sleepMode) {
      SleepTimerMode.off => tr('Tắt', 'Off'),
      SleepTimerMode.duration => tr('Còn $minutes phút', '$minutes min left'),
      SleepTimerMode.endOfTrack => tr('Hết bài này', 'After this song'),
      SleepTimerMode.endOfAlbum => tr('Hết danh sách', 'After playlist'),
    };
  }

  @visibleForTesting
  Future<void> handle(TrayEventDto event) async {
    final c = _controller;
    switch (event.action) {
      case TrayActionDto.open:
        await _showApp();
      case TrayActionDto.togglePause:
        await c.togglePause();
      case TrayActionDto.previous:
        await c.prevTrack();
      case TrayActionDto.next:
        await c.nextTrack();
      case TrayActionDto.toggleLike:
        await c.toggleCurrentTrackFavorite();
      case TrayActionDto.toggleMute:
        await c.toggleMute();
      case TrayActionDto.setVolume:
        await c.setVolume(event.volume);
      case TrayActionDto.cycleSleep:
        c.cycleSleepTimer();
      case TrayActionDto.toggleMiniPlayer:
        await c.toggleFloatingMiniPlayer();
      case TrayActionDto.settings:
        c.setSection(NavSection.settings);
        await _showApp();
      case TrayActionDto.quit:
        await Win32Bridge.quit();
    }
  }

  Future<void> _showApp() async {
    if (_controller.floatingMiniPlayer) {
      await _controller.toggleFloatingMiniPlayer();
    }
    await Win32Bridge.showWindow();
  }

  /// Gửi ảnh bìa sau khi menu đã mở, để menu không phải chờ tải ảnh.
  Future<void> _sendCover() async {
    final snap = _controller.snapshot;
    final url = snap.hasTrack ? snap.coverArt ?? '' : '';
    final asset = snap.hasTrack ? refArtFor(snap.title) : null;
    final key = url.isNotEmpty ? url : asset ?? '';
    if (key == _coverKey) return;
    _coverKey = key;
    final cover = key.isEmpty ? null : await _loadCover(url, asset);
    if (_coverKey == key) await rust.trayMenuSetCover(cover: cover);
  }

  static Future<TrayCoverDto?> _loadCover(String url, String? asset) async {
    final ImageProvider source;
    if (url.startsWith('http://') || url.startsWith('https://')) {
      source = NetworkImage(url);
    } else if (url.isNotEmpty) {
      source = FileImage(File(url));
    } else {
      source = AssetImage(asset!);
    }
    final image = await _resolve(source);
    if (image == null) return null;
    try {
      final zoom = await SpyCoverAutoZoom.scaleFor(assetPath: asset, url: url);
      final pixels = await _square(image, zoom);
      return pixels == null
          ? null
          : TrayCoverDto(side: _coverSide, rgba: pixels.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  }

  static Future<ui.Image?> _resolve(ImageProvider source) {
    final done = Completer<ui.Image?>();
    final stream = source.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    void finish(ui.Image? image) {
      stream.removeListener(listener);
      if (done.isCompleted) {
        image?.dispose();
      } else {
        done.complete(image);
      }
    }

    listener = ImageStreamListener((info, _) {
      final image = info.image.clone();
      info.dispose();
      finish(image);
    }, onError: (_, _) => finish(null));
    stream.addListener(listener);
    return done.future;
  }

  /// Cắt phần giữa ảnh thành hình vuông, giống ảnh bìa trong app.
  static Future<ByteData?> _square(ui.Image image, double zoom) async {
    final side = Size(
      image.width.toDouble(),
      image.height.toDouble(),
    ).shortestSide;
    final center = Offset(image.width / 2, image.height / 2);
    const target = Rect.fromLTWH(0, 0, _coverSide + 0.0, _coverSide + 0.0);
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      image,
      Rect.fromCenter(center: center, width: side / zoom, height: side / zoom),
      target,
      Paint()..filterQuality = FilterQuality.medium,
    );
    final picture = recorder.endRecording();
    try {
      final square = await picture.toImage(_coverSide, _coverSide);
      try {
        return await square.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        );
      } finally {
        square.dispose();
      }
    } finally {
      picture.dispose();
    }
  }
}
