import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Offset;

import 'package:spytify_ferrum/l10n/tr.dart';

/// Các kiểu sóng nền, xếp theo thứ tự mở khóa.
enum SpyWave {
  ribbon(0),
  rain(30),
  ripple(60),
  columns(120),
  radar(300),
  dunes(600),
  fingerprint(1200),
  galaxy(1800);

  const SpyWave(this.minutes);

  /// Số phút nghe cần có để mở.
  final int minutes;

  String get label => switch (this) {
    ribbon => tr('Dải lụa', 'Silk'),
    rain => tr('Mưa đêm', 'Night rain'),
    ripple => tr('Gợn nước', 'Ripples'),
    columns => tr('Cột nhạc', 'Equalizer'),
    radar => tr('Radar', 'Radar'),
    dunes => tr('Đồi cát', 'Dunes'),
    fingerprint => tr('Dấu vân tay', 'Fingerprint'),
    galaxy => tr('Thiên hà', 'Galaxy'),
  };

  String get description => switch (this) {
    ribbon => tr('Kiểu gốc của Spytify', 'The Spytify original'),
    rain => tr('Mưa rơi theo nhịp', 'Falls with the beat'),
    ripple => tr('Lan ra từ tâm', 'Spreads from the center'),
    columns => tr('Nhảy theo âm trầm', 'Jumps with the bass'),
    radar => tr('Tia quét tìm tín hiệu', 'Sweeps for a signal'),
    dunes => tr('Các lớp đồi trôi', 'Drifting layers'),
    fingerprint => tr('Dấu vết điệp viên', "A spy's trace"),
    galaxy => tr('Hai nhánh sao xoay', 'Two spinning arms'),
  };

  static SpyWave fromName(Object? name) =>
      values.where((wave) => wave.name == name).firstOrNull ?? ribbon;
}

/// Một lần bấm vào sóng: đổi từ [from] sang [to], lan ra từ [at].
///
/// Hai kiểu giống nhau khi người dùng chưa mở thêm sóng nào.
class WaveSwitch {
  WaveSwitch({required this.from, required this.to, required this.at});

  final SpyWave from;
  final SpyWave to;

  /// Chỗ vừa bấm, theo tọa độ cửa sổ.
  final Offset at;
}

/// "45 phút", "2 giờ", "1 giờ 5 phút".
String listeningTimeLabel(int minutes) {
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  final h = tr('$hours giờ', '$hours ${hours == 1 ? 'hour' : 'hours'}');
  final m = tr('$rest phút', '$rest min');
  if (hours == 0) return m;
  return rest == 0 ? h : '$h $m';
}

/// Đếm thời gian nhạc thật sự phát trên máy này và kiểu sóng đang dùng.
class ListeningWaves {
  ListeningWaves(this._file);

  /// Null thì chỉ giữ trong bộ nhớ, dùng khi chạy thử.
  final File? _file;

  /// Hai lần báo cách nhau lâu hơn mức này nghĩa là máy vừa ngủ, không tính.
  static const _maxGap = Duration(seconds: 3);
  static const _saveEvery = Duration(minutes: 1);

  SpyWave selected = SpyWave.ribbon;
  Duration listened = Duration.zero;
  Duration _saved = Duration.zero;
  Duration? _lastTick;

  /// Lịch sử nghe có từ trước đã được cộng vào hay chưa.
  bool _historyCounted = false;
  bool get historyCounted => _historyCounted;

  int get minutes => listened.inMinutes;

  bool isUnlocked(SpyWave wave) => minutes >= wave.minutes;

  SpyWave? get next =>
      SpyWave.values.where((wave) => !isUnlocked(wave)).firstOrNull;

  void load() {
    try {
      final file = _file;
      if (file == null || !file.existsSync()) return;
      final data = jsonDecode(file.readAsStringSync());
      if (data is! Map) return;
      final seconds = data['listenedSeconds'];
      if (seconds is num && seconds.isFinite && seconds > 0) {
        listened = _saved = Duration(seconds: seconds.toInt());
      }
      _historyCounted = data['historyCounted'] == true;
      selected = SpyWave.fromName(data['wave']);
      if (!isUnlocked(selected)) selected = SpyWave.ribbon;
    } catch (_) {
      // File hỏng thì đếm lại từ đầu, không chặn việc mở app.
    }
  }

  void save() {
    _saved = listened;
    try {
      final file = _file;
      if (file == null) return;
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        jsonEncode({
          'listenedSeconds': listened.inSeconds,
          'historyCounted': _historyCounted,
          'wave': selected.name,
        }),
      );
    } catch (_) {}
  }

  /// Cộng thời lượng các bài đã nghe trước khi có tính năng này, chỉ một lần.
  void countHistory(Iterable<Duration> tracks) {
    if (_historyCounted || tracks.isEmpty) return;
    _historyCounted = true;
    // Đã tự đếm rồi thì các bài trong lịch sử chính là phần vừa đếm.
    if (listened >= _saveEvery) return save();
    // Bản phối dài hàng giờ chỉ tính tới 10 phút, vì lịch sử không ghi nghe bao lâu.
    const cap = Duration(minutes: 10);
    for (final length in tracks) {
      listened += length > cap ? cap : length;
    }
    save();
  }

  /// Gọi mỗi khi trình phát báo trạng thái, [now] là đồng hồ chỉ chạy tới.
  /// Trả về kiểu sóng vừa mở khóa.
  SpyWave? tick({required bool playing, required Duration now}) {
    final last = _lastTick;
    _lastTick = playing ? now : null;
    if (last == null) return null;
    final gap = now - last;
    if (gap.isNegative || gap > _maxGap) return null;
    final before = minutes;
    listened += gap;
    final unlocked = SpyWave.values
        .where((wave) => wave.minutes > before && wave.minutes <= minutes)
        .lastOrNull;
    if (unlocked != null || !playing || listened - _saved >= _saveEvery) {
      save();
    }
    return unlocked;
  }
}
