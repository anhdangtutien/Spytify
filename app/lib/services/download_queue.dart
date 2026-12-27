import 'package:flutter/foundation.dart';
import 'package:spytify_ferrum/services/offline_instrumentals.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';

/// Một lượt tải, có thể là cả album hoặc một bài.
class DownloadBatch {
  DownloadBatch({
    required this.key,
    required this.title,
    required this.isAlbum,
    required this.tracks,
    required this.targets,
    this.videoHeight,
    this.withInstrumental = false,
    this.skipDuplicates = true,
  });

  /// Nhận ra lượt tải khi mở lại cửa sổ của cùng album hoặc cùng bài.
  final String key;
  final String title;
  final bool isAlbum;

  /// Mọi bài trong danh sách, còn [targets] là những bài được chọn để tải.
  final List<TrackItem> tracks;
  final List<TrackItem> targets;

  /// Có giá trị khi tải kèm video.
  final int? videoHeight;
  final bool withInstrumental;
  final bool skipDuplicates;

  int done = 0;
  TrackItem? current;
  bool finished = false;

  final List<TrackItem> withoutInstrumental = [];
  int failedInstrumentals = 0;
  int failedOriginals = 0;

  bool get hasProblem =>
      withoutInstrumental.isNotEmpty ||
      failedInstrumentals > 0 ||
      failedOriginals > 0;
}

/// Tải lần lượt từng lượt, không phụ thuộc cửa sổ nào đang mở.
class DownloadQueue extends ChangeNotifier {
  DownloadQueue(this._controller);

  final FerrumController _controller;
  final List<DownloadBatch> _batches = [];
  Future<void> _tail = Future.value();
  bool _disposed = false;

  /// Lượt nên hiện ra ngoài: lượt đang tải, hoặc lượt tải xong còn bài lỗi.
  DownloadBatch? get shown =>
      _batches.where((b) => !b.finished).firstOrNull ?? _batches.lastOrNull;

  DownloadBatch? find(String key) =>
      _batches.where((b) => b.key == key).firstOrNull;

  /// Hoàn tất khi [batch] tải xong. Lượt có bài lỗi được giữ lại tới khi
  /// người dùng mở xem.
  Future<void> add(DownloadBatch batch) {
    _batches
      ..removeWhere((b) => b.key == batch.key && b.finished)
      ..add(batch);
    notifyListeners();
    return _tail = _tail.then((_) => _run(batch));
  }

  void remove(DownloadBatch batch) {
    if (_batches.remove(batch)) notifyListeners();
  }

  Future<void> _run(DownloadBatch batch) async {
    for (final track in batch.targets) {
      if (_disposed) return;
      batch.current = track;
      notifyListeners();
      await _download(batch, track);
      batch.done++;
    }
    if (_disposed) return;
    batch
      ..current = null
      ..finished = true;
    if (!batch.hasProblem) _batches.remove(batch);
    notifyListeners();
  }

  Future<void> _download(DownloadBatch batch, TrackItem track) async {
    final c = _controller;
    final height = batch.videoHeight;
    bool saved() => height != null
        ? c.isTrackVideoDownloaded(track)
        : c.isTrackDownloaded(track);
    // Chỉ thêm bản không lời thì không tải lại bài gốc đã có.
    if (!batch.withInstrumental || !saved()) {
      try {
        if (height != null) {
          await c.downloadTrackMp4(track, maxHeight: height);
        } else {
          await c.downloadTrackOffline(
            track,
            skipDuplicates: batch.skipDuplicates,
          );
        }
      } catch (_) {
        // Một bài lỗi không được chặn các bài sau.
      }
      if (!saved()) batch.failedOriginals++;
    }
    if (!batch.withInstrumental) return;
    switch (await c.downloadInstrumental(track)) {
      case InstrumentalDownload.notFound:
        batch.withoutInstrumental.add(track);
      case InstrumentalDownload.failed:
        batch.failedInstrumentals++;
      case InstrumentalDownload.saved || InstrumentalDownload.alreadySaved:
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
