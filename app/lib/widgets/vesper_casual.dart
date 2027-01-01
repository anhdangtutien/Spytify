import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/vesper_rig.dart';

typedef _Part = ({int key, bool mouth});
typedef _Blend = ({int key, double mix});

/// Vùng uốn mềm trong ảnh: đầy ở tâm, tắt dần ra mép.
class _Bend {
  _Bend(List<double> v)
    : x = v[0],
      y = v[1],
      rx = v[2],
      ry = v[3],
      dx = v[4],
      dy = v[5],
      zoomX = v[6],
      zoomY = v[7],
      turn = v[8] * math.pi / 180,
      onHead = v[9] == 1;

  final double x, y, rx, ry, dx, dy, zoomX, zoomY, turn;

  /// Toạ độ tính trên đầu ở dáng chờ, tự đi theo đầu ở khung khác.
  final bool onHead;
}

/// Một khung chuyển động: lấy hình nào, ghép mắt miệng nào, uốn ra sao.
class _Pose {
  _Pose(Map<String, dynamic> raw)
    : key = raw['k'] as int,
      move = switch (raw['m']) {
        final List<dynamic> v => _numbers(v),
        _ => _none,
      },
      blend = switch (raw['b']) {
        [final int key, final num mix] => (key: key, mix: mix.toDouble()),
        _ => null,
      },
      parts = [
        for (final p in raw['p'] as List? ?? const [])
          (key: (p as List)[0] as int, mouth: p[1] == 1),
      ],
      bends = [
        for (final b in raw['w'] as List? ?? const [])
          _Bend(_numbers(b as List)),
      ];

  static final _none = List.filled(9, 0.0);
  static List<double> _numbers(List<dynamic> v) => [
    for (final n in v) (n as num).toDouble(),
  ];

  final int key;
  final List<double> move;
  final _Blend? blend;
  final List<_Part> parts;
  final List<_Bend> bends;

  double get tilt => move[0];
  double get headX => move[1];
  double get headY => move[2];
  double get blush => move[3];
  double get breath => move[4];
  double get shrug => move[5];
  double get squash => move[6];
  double get hop => move[7];
  double get lean => move[8];

  Iterable<int> get keys sync* {
    yield key;
    if (blend case final blend?) yield blend.key;
    for (final part in parts) {
      yield part.key;
    }
  }
}

/// Bảng chuyển động của bộ casual, do công cụ `vesper-anim` xuất ra.
class VesperCasualMotion {
  VesperCasualMotion._(this._heads, this._actions);

  factory VesperCasualMotion.parse(String json) {
    final raw = jsonDecode(json) as Map<String, dynamic>;
    return VesperCasualMotion._(
      [for (final h in raw['heads'] as List) _Pose._numbers(h as List)],
      {
        for (final MapEntry(:key, :value) in (raw['actions'] as Map).entries)
          key as String: [
            for (final p in value as List) _Pose(p as Map<String, dynamic>),
          ],
      },
    );
  }

  static const folder = 'assets/vesper/casual';
  static Future<VesperCasualMotion>? _loading;
  static Future<VesperCasualMotion> load() => _loading ??= rootBundle
      .loadString('$folder/motion.json', cache: false)
      .then(VesperCasualMotion.parse);

  /// Từ chỗ trên đầu ở dáng chờ sang chỗ tương ứng ở từng khung hình.
  final List<List<double>> _heads;
  final Map<String, List<_Pose>> _actions;

  Iterable<String> get actions => _actions.keys;
}

/// Vesper trong bộ casual. Nghe theo [VesperRig] về lúc nào nghĩ, nhún nhạc hay
/// ngủ, rồi phát động tác đã dựng sẵn.
class VesperCasual {
  VesperCasual(this._motion, {Future<ui.Image> Function(int)? image})
    : _image = image ?? _asset;

  final VesperCasualMotion _motion;
  final Future<ui.Image> Function(int) _image;

  static const _fps = 24.0;

  /// Nhịp thở cuối của động tác ngủ, lặp tới khi tỉnh.
  static const _dozing = 2.48;
  static const _swap = 0.16;
  static const _ahead = 14;
  static const _kept = 36;
  static const _loops = {'idle', 'thinking', 'music'};

  /// Kích thước ảnh, và mép trái của nó trong khung gốc.
  static const _width = 390.0;
  static const _height = 1280.0;
  static const _left = 150.0;
  static const _feet = 1236.0;

  String _action = 'idle';
  double _at = 0;
  _Pose? _shown;
  _Pose? _leaving;
  double _fade = 1;
  bool _closed = false;

  /// Giữ theo thứ tự dùng gần nhất.
  final Map<int, ui.Image> _ready = {};
  final Set<int> _asked = {};

  String get action => _action;

  static Future<ui.Image> _asset(int key) async {
    final data = await rootBundle.load(
      '${VesperCasualMotion.folder}/$key.webp',
    );
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    return image;
  }

  void dispose() {
    _closed = true;
    for (final image in _ready.values) {
      image.dispose();
    }
    _ready.clear();
  }

  /// Phát một động tác rồi trở về trạng thái đang có.
  void play(String action) {
    // Đang ngủ thì phải giật mình dậy trước.
    if (_action == 'sleep' || !_motion._actions.containsKey(action)) return;
    _go(action);
  }

  void _go(String action) {
    _action = action;
    _at = 0;
    _leaving = _shown;
    _fade = 0;
  }

  void frame(VesperRig rig, double dt) {
    final rest = rig.thinking
        ? 'thinking'
        : rig.dancing
        ? 'music'
        : 'idle';
    final poses = _motion._actions[_action]!;
    final seconds = poses.length / _fps;
    _at += dt.clamp(0.0, 0.1);
    if (_action == 'sleep') {
      if (!rig.asleep) {
        _go('wake');
      } else if (_at >= seconds) {
        _at -= _dozing;
      }
    } else if (rig.asleep) {
      _go('sleep');
    } else if (_loops.contains(_action)) {
      if (_action != rest) {
        _go(rest);
      } else {
        _at %= seconds;
      }
    } else if (_at >= seconds || (rig.thinking && _action != 'wake')) {
      // Mọi động tác kết thúc ở dáng chờ, nên nối thẳng được.
      _go(rest);
    }
    final now = _motion._actions[_action]!;
    // Máy giảm chuyển động thì chỉ đổi dáng, không cử động.
    final index = rig.still
        ? (_action == 'idle' ? 0 : now.length ~/ 2)
        : (_at * _fps).floor().clamp(0, now.length - 1);
    final next = [
      for (var i = 0; i < _ahead; i++)
        now[rig.still ? index : (index + i) % now.length],
    ];
    _prepare({for (final pose in next) ...pose.keys});
    if (next.first.keys.every(_ready.containsKey)) {
      _shown = next.first;
      _fade = rig.still ? 1 : math.min(1, _fade + dt / _swap);
    }
    if (_fade >= 1) _leaving = null;
  }

  void _prepare(Set<int> keys) {
    for (final key in keys) {
      if (_ready.remove(key) case final image?) {
        _ready[key] = image;
      } else if (_asked.add(key)) {
        unawaited(
          _image(key).then((image) {
            _asked.remove(key);
            _closed ? image.dispose() : _ready[key] = image;
          }, onError: (Object _) {}),
        );
      }
    }
    if (_ready.length <= _kept) return;
    final used = {...keys, ...?_shown?.keys, ...?_leaving?.keys};
    final old = _ready.keys.where((k) => !used.contains(k)).toList();
    for (final key in old.take(_ready.length - _kept)) {
      _ready.remove(key)!.dispose();
    }
  }

  void paint(Canvas canvas) {
    final shown = _shown;
    if (shown == null) return;
    if (_leaving case final leaving?) {
      _figure(canvas, leaving);
      canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, _fade));
      _figure(canvas, shown);
      canvas.restore();
    } else {
      _figure(canvas, shown);
    }
  }

  static double _smooth(double from, double to, double x) {
    final p = ((x - from) / (to - from)).clamp(0.0, 1.0);
    return p * p * (3 - 2 * p);
  }

  static Offset _apply(List<double> m, double x, double y) =>
      Offset(m[0] * x + m[1] * y + m[2], m[3] * x + m[4] * y + m[5]);

  static List<double> _invert(List<double> m) {
    final [a, b, c, d, e, f] = m;
    final k = 1 / (a * e - b * d);
    return [
      e * k,
      -b * k,
      (b * f - c * e) * k,
      -d * k,
      a * k,
      (c * d - a * f) * k,
    ];
  }

  static List<double> _after(List<double> second, List<double> first) {
    final [a, b, c, d, e, f] = second;
    final [p, q, r, s, t, u] = first;
    return [
      a * p + b * s,
      a * q + b * t,
      a * r + b * u + c,
      d * p + e * s,
      d * q + e * t,
      d * r + e * u + f,
    ];
  }

  void _figure(Canvas canvas, _Pose pose) {
    final toHead = _motion._heads[pose.key];
    final fromHead = _invert(toHead);
    final bends = [
      for (final b in pose.bends)
        (b, b.onHead ? _apply(toHead, b.x, b.y) : Offset(b.x, b.y)),
    ];
    final blend = pose.blend;
    // Khung nối: đưa hai đầu về cùng một chỗ rồi mới hoà.
    List<double>? here;
    List<double>? there;
    if (blend != null) {
      final other = _motion._heads[blend.key];
      final between = _invert([
        for (var i = 0; i < 6; i++)
          toHead[i] + (other[i] - toHead[i]) * blend.mix,
      ]);
      here = _after(toHead, between);
      there = _after(other, between);
    }
    Offset pull(Offset p, List<double>? m) => m == null
        ? p
        : Offset.lerp(p, _apply(m, p.dx, p.dy), _smooth(345, 295, p.dy))!;

    Offset source(Offset p) => _undo(pose, bends, p);

    const whole = Rect.fromLTWH(_left, 0, _width, _height);
    _mesh(canvas, _ready[pose.key]!, whole, 16, (p) {
      return (pull(source(p), here), 1);
    });
    if (blend != null) {
      _mesh(canvas, _ready[blend.key]!, whole, 16, (p) {
        return (pull(source(p), there), blend.mix);
      });
    }
    for (final part in pose.parts) {
      final area = part.mouth
          ? const Rect.fromLTRB(344, 260.5, 384, 281.5)
          : const Rect.fromLTRB(305, 195, 419, 249);
      final to = _motion._heads[part.key];
      _mesh(canvas, _ready[part.key]!, _around(toHead, area), 5, (p) {
        final s = pull(source(p), here);
        final h = _apply(fromHead, s.dx, s.dy);
        final x = (h.dx - area.center.dx) / (area.width / 2);
        final y = (h.dy - area.center.dy) / (area.height / 2);
        final r = x * x * x * x + y * y * y * y;
        return (_apply(to, h.dx, h.dy), ((1 - r) / 0.35).clamp(0.0, 1.0));
      });
    }
    if (pose.blush > 0.01) {
      const area = Rect.fromLTRB(308, 240, 412, 274);
      _mesh(canvas, null, _around(toHead, area), 5, (p) {
        final s = pull(source(p), here);
        final h = _apply(fromHead, s.dx, s.dy);
        double spot(double x, double y, double rx, double ry) {
          final dx = (h.dx - x) / rx;
          final dy = (h.dy - y) / ry;
          return _smooth(1, 0.35, dx * dx + dy * dy);
        }

        final w = math.max(
          math.max(spot(331, 262, 22, 10), spot(391, 263, 20, 9)),
          spot(362, 247, 13, 6) * 0.6,
        );
        return (s, w * pose.blush);
      });
    }
  }

  /// Chỗ cần vẽ trên đầu, chừa thêm vì đầu còn nghiêng và cúi.
  static Rect _around(List<double> head, Rect area) => Rect.fromPoints(
    _apply(head, area.left, area.top),
    _apply(head, area.right, area.bottom),
  ).inflate(40);

  /// Điểm trên ảnh ứng với một điểm đang vẽ.
  static Offset _undo(_Pose pose, List<(_Bend, Offset)> bends, Offset at) {
    var x = at.dx;
    var y = at.dy + pose.hop;
    x -= pose.lean * ((_feet - y) / 1170).clamp(0.0, 1.2);
    y = _feet - (_feet - y) / (1 - pose.squash);
    x = 363 + (x - 363) / (1 + pose.squash * 0.45);
    // Hít vào thì ngực nhích lên, từ hông trở xuống đứng yên.
    y += pose.breath * 2.6 * _smooth(600, 420, y);
    y += pose.shrug * _smooth(520, 380, y) * _smooth(285, 325, y);
    // Đầu xoay quanh cổ.
    final w = _smooth(352, 292, y);
    if (w > 0) {
      final angle = -pose.tilt * math.pi / 180;
      final c = math.cos(angle);
      final s = math.sin(angle);
      final dx = x - 363 - pose.headX * w;
      final dy = y - 312 - pose.headY * w;
      x = 363 + dx + (dx * c - dy * s - dx) * w;
      y = 312 + dy + (dx * s + dy * c - dy) * w;
    }
    for (final (b, center) in bends) {
      var dx = x - center.dx;
      var dy = y - center.dy;
      final r = dx * dx / (b.rx * b.rx) + dy * dy / (b.ry * b.ry);
      if (r >= 1) continue;
      final w = (1 - r * r) * (1 - r * r);
      dx -= b.dx * w;
      dy -= b.dy * w;
      final c = math.cos(-b.turn * w);
      final s = math.sin(-b.turn * w);
      x = center.dx + (dx * c - dy * s) / (1 + (b.zoomX - 1) * w);
      y = center.dy + (dx * s + dy * c) / (1 + (b.zoomY - 1) * w);
    }
    return Offset(x, y);
  }

  /// Vẽ [image] qua một lưới, [from] cho biết mỗi nút lấy chỗ nào trên ảnh và
  /// đậm bao nhiêu. Không có ảnh thì nhuộm má hồng.
  static void _mesh(
    Canvas canvas,
    ui.Image? image,
    Rect area,
    double cell,
    (Offset, double) Function(Offset) from,
  ) {
    final columns = (area.width / cell).ceil();
    final rows = (area.height / cell).ceil();
    final count = (columns + 1) * (rows + 1);
    final points = Float32List(count * 2);
    final texture = Float32List(count * 2);
    final colors = Int32List(count);
    final strength = Float32List(count);
    for (var i = 0, row = 0; row <= rows; row++) {
      for (var column = 0; column <= columns; column++, i++) {
        final p = Offset(area.left + column * cell, area.top + row * cell);
        final (at, mix) = from(p);
        points[i * 2] = p.dx;
        points[i * 2 + 1] = p.dy;
        texture[i * 2] = at.dx - _left;
        texture[i * 2 + 1] = at.dy;
        strength[i] = mix;
        colors[i] = image == null
            ? 0xFFFF0000 |
                  (255 - 76 * mix).round() << 8 |
                  (255 - 51 * mix).round()
            : (mix * 255).round() << 24 | 0xFFFFFF;
      }
    }
    final indices = <int>[];
    for (var row = 0; row < rows; row++) {
      for (var column = 0; column < columns; column++) {
        final a = row * (columns + 1) + column;
        final c = a + columns + 1;
        if (strength[a] + strength[a + 1] + strength[c] + strength[c + 1] ==
            0) {
          continue;
        }
        indices.addAll([a, a + 1, c, a + 1, c + 1, c]);
      }
    }
    if (indices.isEmpty) return;
    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      points,
      textureCoordinates: image == null ? null : texture,
      colors: colors,
      indices: Uint16List.fromList(indices),
    );
    final paint = Paint();
    if (image == null) {
      paint.blendMode = BlendMode.multiply;
    } else {
      paint.shader = ui.ImageShader(
        image,
        TileMode.decal,
        TileMode.decal,
        Matrix4.identity().storage,
        filterQuality: FilterQuality.medium,
      );
    }
    canvas.drawVertices(
      vertices,
      image == null ? BlendMode.dst : BlendMode.modulate,
      paint,
    );
    vertices.dispose();
  }
}
