import 'package:flutter/foundation.dart';
import 'package:spytify_ferrum/services/remote/remote_host.dart';
import 'package:spytify_ferrum/services/remote/remote_models.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';

/// Nối Remote vào trình phát của app. Lệnh đi qua đúng các hàm mà nút trên màn
/// hình dùng, nên giao diện máy tính luôn khớp với điện thoại.
class FerrumRemotePlayer implements RemotePlayer {
  const FerrumRemotePlayer(this._controller);

  final FerrumController _controller;

  @override
  Listenable get changes => _controller;

  @override
  RemotePlayback get playback {
    final s = _controller.snapshot;
    return RemotePlayback(
      hasTrack: s.hasTrack,
      playing: s.isPlaying,
      loading: s.isLoading,
      live: _controller.isLiveStream,
      trackId: s.trackId,
      title: s.title,
      artist: s.artist,
      cover: RemotePlayback.webCover(s.coverArt),
      position: s.positionSec,
      duration: s.durationSec.toInt(),
      volume: s.volume,
      repeat: s.repeatMode,
      shuffle: s.shuffle,
      queueIndex: s.queueIndex,
    );
  }

  @override
  List<TrackItem> get queue => _controller.queue;

  @override
  RemoteTrack describe(Object track) {
    final t = track as TrackItem;
    return RemoteTrack(
      id: t.id,
      title: t.title,
      artist: t.artist,
      cover: RemotePlayback.webCover(t.coverArt),
      duration: t.durationSecs.toInt(),
    );
  }

  @override
  Future<void> refresh() => _controller.refreshHiddenPlayback();

  @override
  Future<void> setPlaying(bool playing) async {
    final s = _controller.snapshot;
    if (s.hasTrack && s.isPlaying != playing) await _controller.togglePause();
  }

  @override
  Future<void> next() => _controller.nextTrack();

  @override
  Future<void> previous() => _controller.prevTrack();

  @override
  Future<void> seek(int seconds) async {
    if (!_controller.isLiveStream) await _controller.seekTo(seconds);
  }

  @override
  Future<void> setVolume(double volume) => _controller.setVolume(volume);

  @override
  Future<void> toggleShuffle() => _controller.toggleShuffle();

  @override
  Future<void> cycleRepeat() => _controller.cycleRepeatMode();

  @override
  Future<void> playQueueIndex(int index) => _controller.playQueueIndex(index);

  @override
  Future<void> removeFromQueue(int index) => _controller.removeFromQueue(index);

  @override
  Future<void> moveInQueue(int from, int to) =>
      _controller.reorderQueue(from, to);
}
