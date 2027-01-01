import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/vesper_outfit.dart';

/// Việc chibi đang làm. Mỗi việc là một ảnh trong `assets/vesper/chibi/`, riêng
/// [music] của bộ điệp viên dùng ảnh [idle] nhắm mắt.
enum VesperMood {
  idle,
  music,
  loading,
  thinking,
  confused,
  sleep,
  greeting,
  annoyed,
  found;

  /// Các dáng có sẵn ảnh nhắm mắt để chớp.
  bool _blinks(VesperOutfit outfit) => switch (this) {
    idle || greeting || thinking => true,
    music || confused || annoyed => outfit == VesperOutfit.spy,
    _ => false,
  };

  String _art(VesperOutfit outfit) => switch (outfit) {
    VesperOutfit.spy => this == music ? idle.name : name,
    VesperOutfit.casual => 'casual_$name',
  };

  /// Mọi ảnh dáng này cần, để test kiểm tra không thiếu ảnh nào.
  @visibleForTesting
  List<String> pictures(VesperOutfit outfit) => [
    for (final width in VesperChibiState._widths)
      for (final shut in ['', if (_blinks(outfit)) '_shut'])
        'assets/vesper/chibi/${_art(outfit)}${shut}_$width.webp',
  ];
}

/// Phần hình được vẽ, tính theo ảnh gốc 2048 x 2048.
enum VesperCrop {
  full(Rect.fromLTWH(120, -130, 1810, 2130)),
  half(Rect.fromLTWH(300, 10, 1440, 1419)),
  face(Rect.fromLTWH(660, 460, 720, 720));

  const VesperCrop(this.rect);

  final Rect rect;
}

/// Chibi Vesper cử động bằng cách uốn lưới trên ảnh tĩnh, nên mỗi dáng chỉ cần
/// một ảnh và một ảnh nhắm mắt.
class VesperChibi extends StatefulWidget {
  const VesperChibi({
    super.key,
    required this.mood,
    required this.crop,
    required this.size,
    this.outfit = VesperOutfit.spy,
    this.greeting = false,
    this.taps = 0,
    this.still = false,
  });

  final VesperMood mood;
  final VesperCrop crop;
  final Size size;
  final VesperOutfit outfit;

  /// Vẫy tay, khi con trỏ đang ở trên nút. Để lâu không bấm thì chibi dỗi.
  final bool greeting;

  /// Tăng lên một là chibi nhảy lên một lúc.
  final int taps;

  /// Giữ yên hình, chỉ đổi dáng theo [mood].
  final bool still;

  @override
  State<VesperChibi> createState() => VesperChibiState();
}

@visibleForTesting
class VesperChibiState extends State<VesperChibi> {
  /// Dùng [Timer] thay cho Ticker như hạt sóng ở Trang chủ, để app không phải
  /// dựng lại mọi khung hình chỉ vì chibi.
  static const _frame = Duration(milliseconds: 40);
  static const _calmFrame = Duration(milliseconds: 80);
  static const double _jumpSeconds = 1.4;
  static const double _swapSeconds = 0.24;
  static const double _blinkSeconds = 0.14;
  static const double _patience = 5;

  final _random = math.Random();
  final _pose = ValueNotifier<_Pose?>(null);
  Timer? _timer;

  double _now = 0;
  double _since = 0;
  double _jumpUntil = -1;
  double _blinkAt = 2;
  double _greetedAt = 0;

  /// Lúc bắt đầu nhún để đổi dáng, null khi không đổi.
  double? _swapAt;
  late VesperMood _shown = widget.mood;

  /// Dáng đang hiện.
  VesperMood get shown => _shown;

  /// Mắt đang nhắm, kể cả lúc chớp.
  bool get eyesShut => _shown == VesperMood.music || _now > _blinkAt;

  VesperMood get _wanted => !widget.still && _now < _jumpUntil
      ? VesperMood.found
      : widget.greeting
      ? !widget.still && _now - _greetedAt > _patience
            ? VesperMood.annoyed
            : VesperMood.greeting
      : widget.mood;

  @override
  void didUpdateWidget(VesperChibi oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.taps > oldWidget.taps) {
      _jumpUntil = _now + _jumpSeconds;
      _greetedAt = _jumpUntil;
    }
    if (widget.greeting && !oldWidget.greeting) _greetedAt = _now;
    if (widget.still != oldWidget.still ||
        widget.mood != oldWidget.mood ||
        widget.outfit != oldWidget.outfit ||
        widget.greeting != oldWidget.greeting ||
        widget.taps != oldWidget.taps) {
      _run();
    }
    if (widget.size != oldWidget.size || widget.crop != oldWidget.crop) _fit();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pose.dispose();
    super.dispose();
  }

  void _run() {
    _timer?.cancel();
    if (widget.still) {
      _swapAt = null;
      _blinkAt = _now + 2;
      _shown = _wanted;
      _since = _now;
      _show(const _Motion());
      return;
    }
    _step();
  }

  void _step() {
    if (_wanted != _shown) _swapAt ??= _now;
    var squash = 0.0;
    if (_swapAt case final at?) {
      final k = (_now - at) / _swapSeconds;
      if (k >= 0.5 && _wanted != _shown) {
        _shown = _wanted;
        _since = _now;
      }
      if (k >= 1) {
        _swapAt = null;
      } else {
        squash = 0.13 * math.sin(k * math.pi);
      }
    }
    if (_now > _blinkAt + _blinkSeconds) {
      _blinkAt = _now + 2.4 + _random.nextDouble() * 3;
    }
    _show(_Motion.of(_shown, widget.outfit, _now - _since, squash));
    final calm =
        _swapAt == null &&
        (_shown == VesperMood.idle || _shown == VesperMood.sleep);
    final wait = calm ? _calmFrame : _frame;
    _timer = Timer(wait, () {
      _now += wait.inMilliseconds / 1000;
      _step();
    });
  }

  void _show(_Motion motion) {
    final outfit = widget.outfit;
    final name = _shown._art(outfit);
    final shut = eyesShut && _shown._blinks(outfit)
        ? _art('${name}_shut')
        : null;
    final image = shut ?? _art(name);
    // Ảnh mới chưa tải xong thì giữ hình cũ, khỏi chớp trống.
    if (image != null) {
      _pose.value = _Pose(image, _shown, outfit, motion);
    }
  }

  static final Map<String, ui.Image?> _images = {};

  /// Mỗi ảnh có sẵn bốn cỡ, vì thu nhỏ quá nửa khi vẽ lưới thì nét bị răng cưa.
  static const _widths = [200, 400, 640, 1000];
  int? _width;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _fit();
  }

  /// Chọn cỡ ảnh vừa với khung, lần đầu thì bắt đầu cử động luôn.
  void _fit() {
    final need =
        2048 *
        widget.size.width /
        widget.crop.rect.width *
        MediaQuery.devicePixelRatioOf(context);
    final width = _widths.firstWhere(
      (w) => w >= need * 0.9,
      orElse: () => _widths.last,
    );
    if (width == _width) return;
    final first = _width == null;
    _width = width;
    if (first) {
      _run();
    } else if (widget.still) {
      _show(const _Motion());
    }
  }

  ui.Image? _art(String name) {
    name = '${name}_$_width';
    if (!_images.containsKey(name)) {
      _images[name] = null;
      unawaited(_load(name));
    }
    return _images[name];
  }

  Future<void> _load(String name) async {
    try {
      final data = await rootBundle.load('assets/vesper/chibi/$name.webp');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      _images[name] = (await codec.getNextFrame()).image;
      codec.dispose();
      // Đang đứng yên thì không có nhịp nào khác vẽ lại.
      if (mounted && widget.still) _show(const _Motion());
    } catch (_) {
      _images.remove(name);
    }
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: widget.size,
      painter: _ChibiPainter(_pose, widget.crop),
    ),
  );
}

class _Pose {
  const _Pose(this.image, this.mood, this.outfit, this.motion);

  final ui.Image image;
  final VesperMood mood;
  final VesperOutfit outfit;
  final _Motion motion;
}

/// Độ lệch của từng phần so với ảnh gốc. Góc tính bằng radian, quãng tính theo
/// ảnh 2048.
class _Motion {
  const _Motion({
    this.tilt = 0,
    this.breath = 0,
    this.arm = 0,
    this.sleeve = 0,
    this.flap = 0,
    this.hair = 0,
    this.lift = 0,
    this.bob = 0,
    this.squash = 0,
    this.spin = 0,
  });

  /// Cử động của [mood] sau [t] giây, thêm độ nhún [extra] lúc đổi dáng.
  factory _Motion.of(
    VesperMood mood,
    VesperOutfit outfit,
    double t,
    double extra,
  ) {
    double s(double x) => math.sin(x);
    final casual = outfit == VesperOutfit.casual;
    switch (mood) {
      case VesperMood.idle when casual:
        // Nghiêng đầu làm nũng, thỉnh thoảng nhún hai cái.
        final k = t % 4.2;
        return _Motion(
          breath: 0.010 * s(t * 2.1),
          tilt: 0.055 * s(t * 1.1),
          hair: 0.07 * s(t * 1.1 - 0.6),
          squash:
              (k > 3.2 ? 0.03 * s((k - 3.2) * 2 * math.pi).abs() : 0) + extra,
        );
      case VesperMood.idle:
        return _Motion(
          breath: 0.010 * s(t * 2.1),
          tilt: 0.022 * s(t * 0.9),
          hair: 0.05 * s(t * 1.7),
          squash: extra,
        );
      case VesperMood.music:
        final beat = t / 0.62 * math.pi;
        return _Motion(
          tilt: 0.10 * s(beat),
          bob: 16 * s(beat).abs(),
          breath: 0.014 * s(beat * 2),
          hair: 0.16 * s(beat - 0.7),
          squash: 0.018 * s(beat).abs() + extra,
        );
      case VesperMood.loading:
        return _Motion(
          breath: 0.008 * s(t * 3),
          tilt: 0.03 * s(t * 2.4),
          hair: 0.07 * s(t * 2.4 - 0.6),
          spin: t * 3.2,
          squash: extra,
        );
      case VesperMood.thinking:
        return _Motion(
          tilt: 0.05 + 0.035 * s(t * 1.3),
          breath: 0.009 * s(t * 2),
          hair: 0.06 * s(t * 1.3 - 0.6),
          squash: extra,
        );
      case VesperMood.confused:
        // Lắc đầu vài cái rồi nghỉ.
        final k = t % 3.2;
        return _Motion(
          tilt: k < 0.9
              ? 0.07 * s(k * 2 * math.pi * 2.2) * (1 - k / 0.9)
              : 0.02 * s(k - 0.9),
          breath: 0.008 * s(t * 2.4),
          hair: 0.1 * s(t * 3),
          squash: extra,
        );
      case VesperMood.sleep:
        return _Motion(
          breath: 0.016 * s(t * 1.3),
          tilt: 0.04 + 0.03 * s(t * 1.3 - 0.5),
          bob: 10 + 8 * s(t * 1.3),
          hair: 0.03 * s(t * 1.3),
          spin: t * 0.5,
          squash: extra,
        );
      case VesperMood.greeting:
        return _Motion(
          arm: casual ? 0 : 0.26 * s(t * 9),
          sleeve: casual ? 0.24 * s(t * 8) : 0,
          tilt: (casual ? 0.04 : -0.04) + 0.02 * s(t * 3),
          breath: 0.010 * s(t * 3),
          hair: 0.08 * s(t * 4.5),
          squash: extra,
        );
      case VesperMood.annoyed:
        // Lắc đầu giận dỗi một lúc rồi phồng má thở.
        return _Motion(
          tilt: t < 0.7 ? 0.06 * s(t * 2 * math.pi * 3) : -0.04,
          breath: 0.014 * s(t * 3.4),
          squash: 0.012 * s(t * 3.4).abs() + extra,
          hair: 0.05 * s(t * 2.2),
        );
      case VesperMood.found:
        final k = (t % 0.7) / 0.7;
        return _Motion(
          lift: 480 * k * (1 - k),
          flap: casual ? 0 : 45 * s(t * 16),
          hair: 0.18 * s(t * 9),
          squash: (k < 0.12 ? 0.07 * (1 - k / 0.12) : 0) + extra,
        );
    }
  }

  final double tilt;
  final double breath;

  /// Tay vẫy của bộ điệp viên ở bên phải ảnh, của bộ casual ở bên trái.
  final double arm;
  final double sleeve;
  final double flap;
  final double hair;
  final double lift;
  final double bob;
  final double squash;
  final double spin;

  static double _smooth(double a, double b, double x) {
    final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  static Offset _turn(Offset point, Offset pivot, double angle) {
    final d = point - pivot;
    final s = math.sin(angle);
    final c = math.cos(angle);
    return pivot + Offset(d.dx * c - d.dy * s, d.dx * s + d.dy * c);
  }

  /// Chỗ mới của một điểm trên ảnh: đầu quay quanh cổ, tay quanh khuỷu, tóc đi
  /// trễ theo đầu, thân phồng lên khi thở, chân giữ nguyên.
  Offset move(Offset q) {
    const middle = 1020.0;
    const feet = 1960.0;
    final side = (q.dx - middle).abs();
    final head = 1 - _smooth(930, 1110, q.dy);
    final hand =
        _smooth(1300, 1390, q.dx) *
        _smooth(930, 1010, q.dy) *
        (1 - _smooth(1270, 1400, q.dy));
    final cuff =
        (1 - _smooth(570, 720, q.dx)) *
        _smooth(650, 720, q.dy) *
        (1 - _smooth(950, 1100, q.dy));
    final arms =
        _smooth(330, 560, side) *
        _smooth(560, 660, q.dy) *
        (1 - _smooth(1000, 1200, q.dy));
    final cowlick = _smooth(950, 1030, q.dx) * (1 - _smooth(170, 275, q.dy));
    final tips =
        ((side - 320) / 220).clamp(0.0, 1.0) * _smooth(540, 700, q.dy) * head;
    final chest = _smooth(950, 1100, q.dy) * (1 - _smooth(1300, 1450, q.dy));

    var r = _turn(q, const Offset(1330, 1230), arm * hand);
    r = _turn(r, const Offset(620, 1010), sleeve * cuff);
    r = r.translate(0, -flap * arms);
    r = _turn(r, const Offset(1100, 300), hair * 1.6 * cowlick);
    r = r.translate(0, hair * 90 * tips * (q.dx - middle).sign);
    r = _turn(r, const Offset(middle, 1010), tilt * head);
    r = r.translate(
      (r.dx - middle) * breath * 0.35 * chest,
      bob * head - breath * (feet - q.dy) * 0.5,
    );
    return Offset(
      middle + (r.dx - middle) * (1 + squash * 0.6),
      feet + (r.dy - feet) * (1 - squash) - lift,
    );
  }
}

class _ChibiPainter extends CustomPainter {
  _ChibiPainter(this.pose, this.crop) : super(repaint: pose);

  final ValueNotifier<_Pose?> pose;
  final VesperCrop crop;

  static const double _art = 2048;
  static const int _cells = 24;
  static const double _cell = _art / _cells;

  /// Góc trên trái của ảnh cất bánh răng của băng, lưới không vẽ tới.
  static const int _parts = 4;

  /// Tâm và bán kính bánh răng trên băng. Bánh thứ i cất ở (85 + 171i, 85).
  static const _reels = {
    (VesperOutfit.spy, VesperMood.loading): [
      (Offset(666, 1266), 57.0),
      (Offset(666, 1672), 57.0),
    ],
    (VesperOutfit.spy, VesperMood.sleep): [
      (Offset(632, 1122), 82.0),
      (Offset(1408, 1122), 82.0),
    ],
    (VesperOutfit.casual, VesperMood.loading): [
      (Offset(722, 1260), 57.0),
      (Offset(726, 1631), 59.0),
    ],
  };

  static final Uint16List _indices = () {
    final out = <int>[];
    for (var y = 0; y < _cells; y++) {
      for (var x = 0; x < _cells; x++) {
        if (x < _parts && y < _parts) continue;
        final a = y * (_cells + 1) + x;
        final b = a + _cells + 1;
        out.addAll([a, a + 1, b, b, a + 1, b + 1]);
      }
    }
    return Uint16List.fromList(out);
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final now = pose.value;
    if (now == null) return;
    final image = now.image;
    final motion = now.motion;
    final pixel = image.width / _art;
    final view = crop.rect;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..scale(size.width / view.width, size.height / view.height)
      ..translate(-view.left, -view.top);

    const count = (_cells + 1) * (_cells + 1);
    final spots = Float32List(count * 2);
    final coords = Float32List(count * 2);
    var i = 0;
    for (var y = 0; y <= _cells; y++) {
      for (var x = 0; x <= _cells; x++) {
        final from = Offset(x * _cell, y * _cell);
        final to = motion.move(from);
        spots[i] = to.dx;
        coords[i++] = from.dx * pixel;
        spots[i] = to.dy;
        coords[i++] = from.dy * pixel;
      }
    }
    final mesh = ui.Vertices.raw(
      VertexMode.triangles,
      spots,
      textureCoordinates: coords,
      indices: _indices,
    );
    final shader = ui.ImageShader(
      image,
      TileMode.clamp,
      TileMode.clamp,
      Matrix4.identity().storage,
      filterQuality: FilterQuality.medium,
    );
    canvas.drawVertices(mesh, BlendMode.srcOver, Paint()..shader = shader);
    mesh.dispose();
    shader.dispose();

    final reels = _reels[(now.outfit, now.mood)] ?? const [];
    for (var n = 0; n < reels.length; n++) {
      final (center, radius) = reels[n];
      final at = motion.move(center);
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(motion.spin)
        ..drawImageRect(
          image,
          Rect.fromCircle(
            center: Offset(85 + 171.0 * n, 85) * pixel,
            radius: (radius + 2) * pixel,
          ),
          Rect.fromCircle(center: Offset.zero, radius: radius + 2),
          Paint()..filterQuality = FilterQuality.medium,
        )
        ..restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ChibiPainter old) => old.pose != pose || old.crop != crop;
}
