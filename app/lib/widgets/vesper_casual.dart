import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/vesper_rig.dart';

/// Mở ảnh động của một động tác.
typedef VesperClipOpener = Future<ui.Codec> Function(String action);

/// Một động tác đang phát. Giải mã trước vài khung, khung nào qua thì bỏ.
class _Clip {
  _Clip(this.name, this._open) {
    unawaited(_fill());
  }

  static const _ahead = 5;

  final String name;
  final VesperClipOpener _open;
  ui.Codec? _codec;
  final List<ui.FrameInfo> _ready = [];
  int _decoded = 0;
  int _shown = 0;
  double _at = 0;
  bool _busy = false;
  bool _closed = false;
  bool _broken = false;

  bool get loops => VesperCasual._loops.contains(name);
  ui.Image? get image => _shown == 0 ? null : _ready.firstOrNull?.image;

  /// Đã hiện hết khung cuối, hoặc tệp hỏng nên không còn gì để chờ.
  bool get done {
    final codec = _codec;
    return _broken ||
        !loops &&
            codec != null &&
            _shown >= codec.frameCount &&
            _at >= _length(_ready.first);
  }

  static double _length(ui.FrameInfo frame) =>
      frame.duration.inMicroseconds / 1e6;

  Future<void> _fill() async {
    if (_busy || _closed || _broken) return;
    _busy = true;
    try {
      final codec = _codec ??= await _open(name);
      // Ảnh động tự quay về khung đầu sau khung cuối.
      while (!_closed &&
          _ready.length < _ahead &&
          (loops || _decoded < codec.frameCount)) {
        final frame = await codec.getNextFrame();
        _closed ? frame.image.dispose() : _ready.add(frame);
        _decoded++;
      }
    } on Object {
      _broken = true;
    }
    _busy = false;
    if (_closed) _codec?.dispose();
  }

  void advance(double dt) {
    if (_shown == 0) {
      if (_ready.isNotEmpty) _shown = 1;
    } else {
      _at += dt;
      while (_ready.length > 1 && _at >= _length(_ready.first)) {
        _at -= _length(_ready.first);
        _next();
      }
      // Giải mã không kịp thì chờ ở khung này, không nhảy cóc.
      if (_ready.length == 1) _at = math.min(_at, _length(_ready.first));
    }
    unawaited(_fill());
  }

  /// Tới thẳng khung giữa rồi đứng yên, cho máy giảm chuyển động.
  void pose() {
    final codec = _codec;
    if (_shown == 0) {
      if (_ready.isNotEmpty) _shown = 1;
    }
    if (codec != null && _shown > 0) {
      final target = name == 'idle' ? 1 : codec.frameCount ~/ 2 + 1;
      while (_ready.length > 1 && _shown < target) {
        _next();
      }
    }
    unawaited(_fill());
  }

  void _next() {
    _ready.removeAt(0).image.dispose();
    _shown++;
  }

  void dispose() {
    _closed = true;
    for (final frame in _ready) {
      frame.image.dispose();
    }
    _ready.clear();
    if (!_busy) _codec?.dispose();
  }
}

/// Vesper trong bộ casual. Nghe theo [VesperRig] về lúc nào nghĩ, nhún nhạc hay
/// ngủ, rồi phát động tác đã dựng sẵn. Mỗi động tác là một tệp trong [folder],
/// muốn đổi động tác nào thì thay đúng tệp đó.
class VesperCasual {
  VesperCasual([this._open = _asset]) : _clip = _Clip('greeting', _open);

  static const folder = 'assets/vesper/casual/clip';
  static const actions = [
    ..._loops,
    'sleep',
    'wake',
    'greeting',
    'talking',
    'found',
    'confused',
    'annoyed',
    'tap_face',
    'tap_hat',
    'tap_hair',
    'tap_top',
    'tap_bag',
    'tap_shoes',
    'tap_many',
  ];
  static const _loops = {'idle', 'thinking', 'music', 'doze'};
  static const _swap = 0.16;

  /// Máy giảm chuyển động thì giữ dáng của động tác chừng này giây.
  static const _posed = 2.0;

  /// Chỗ của ảnh trong khung gốc 720 x 1280.
  static const _place = Rect.fromLTWH(56, 0, 608, 1280);

  /// Báo lỗi khi thiếu hình, để nơi gọi dùng bộ khác.
  static Future<VesperCasual> load() async {
    (await _asset('idle')).dispose();
    return VesperCasual();
  }

  static Future<ui.Codec> _asset(String action) async =>
      ui.instantiateImageCodecFromBuffer(
        await ui.ImmutableBuffer.fromAsset('$folder/$action.webp'),
      );

  final VesperClipOpener _open;
  _Clip _clip;
  _Clip? _leaving;
  double _since = 0;
  double _fade = 1;

  String get action => _clip.name;

  void dispose() {
    _clip.dispose();
    _leaving?.dispose();
  }

  /// Phát một động tác rồi trở về trạng thái đang có.
  void play(String action) {
    // Đang ngủ thì phải giật mình dậy trước.
    if (_asleep || !actions.contains(action)) return;
    _go(action);
  }

  bool get _asleep => action == 'sleep' || action == 'doze';

  void _go(String action) {
    // Giữ hình cũ tới khi động tác mới có khung đầu.
    if (_clip.image != null) {
      _leaving?.dispose();
      _leaving = _clip;
    } else {
      _clip.dispose();
    }
    _clip = _Clip(action, _open);
    _since = 0;
    _fade = 0;
  }

  void frame(VesperRig rig, double dt) {
    final step = dt.clamp(0.0, 0.1);
    final rest = rig.thinking
        ? 'thinking'
        : rig.dancing
        ? 'music'
        : 'idle';
    _since += step;
    final done = _clip.done || rig.still && _since > _posed;
    if (_asleep) {
      if (!rig.asleep) {
        _go('wake');
      } else if (action == 'sleep' && done) {
        _go('doze');
      }
    } else if (rig.asleep) {
      _go('sleep');
    } else if (_clip.loops) {
      if (action != rest) _go(rest);
    } else if (done || (rig.thinking && action != 'wake')) {
      // Mọi động tác kết thúc ở dáng chờ, nên nối thẳng được.
      _go(rest);
    }
    rig.still ? _clip.pose() : _clip.advance(step);
    if (_clip.image == null) return;
    _fade = rig.still ? 1 : math.min(1, _fade + step / _swap);
    if (_fade >= 1) {
      _leaving?.dispose();
      _leaving = null;
    }
  }

  void paint(Canvas canvas) {
    // Hình cũ tan sau khi hình mới đã đủ đậm, để người không bị trong suốt.
    if (_leaving?.image case final image?) {
      _draw(canvas, image, math.min(1, 2 - 2 * _fade));
    }
    if (_clip.image case final image?) {
      _draw(canvas, image, _leaving == null ? 1 : _fade);
    }
  }

  static void _draw(Canvas canvas, ui.Image image, double opacity) =>
      canvas.drawImageRect(
        image,
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
        _place,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, opacity),
      );
}
