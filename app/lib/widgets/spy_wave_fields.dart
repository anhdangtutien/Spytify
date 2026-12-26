import 'dart:math' as math;
import 'dart:typed_data';

import 'package:spytify_ferrum/state/listening_waves.dart';

double _clamp01(double x) => x < 0 ? 0 : (x > 1 ? 1 : x);
double _fract(double x) => x - x.floorToDouble();

/// Số giả ngẫu nhiên 0..1 cố định theo [n].
double _hash(double n) => _fract(math.sin(n * 127.1 + 3.7) * 43758.5453);

/// Độ đậm của hạt tại từng ô lưới, theo từng kiểu sóng.
///
/// Phần không đổi theo thời gian (khoảng cách, góc, độ tan) tính một lần cho
/// mỗi cỡ khung, nên mỗi khung hình chỉ còn vài phép tính cho một ô.
abstract class SpyWaveField {
  SpyWaveField(this.columns, this.rows, this.width, this.height, this.pitch)
    : values = Float32List(columns * rows);

  factory SpyWaveField._create(
    SpyWave wave,
    int columns,
    int rows,
    double width,
    double height,
    double pitch,
  ) => switch (wave) {
    SpyWave.ribbon => _Ribbon(columns, rows, width, height, pitch),
    SpyWave.rain => _Rain(columns, rows, width, height, pitch),
    SpyWave.ripple => _Ripple(columns, rows, width, height, pitch),
    SpyWave.columns => _Columns(columns, rows, width, height, pitch),
    SpyWave.radar => _Radar(columns, rows, width, height, pitch),
    SpyWave.dunes => _Dunes(columns, rows, width, height, pitch),
    SpyWave.fingerprint => _Fingerprint(columns, rows, width, height, pitch),
    SpyWave.galaxy => _Galaxy(columns, rows, width, height, pitch),
  };

  /// Đủ cho nền và tám thẻ của màn chọn sóng.
  static const _maxCached = 10;
  static final Map<(SpyWave, double, double, double), SpyWaveField> _cache = {};

  static SpyWaveField of(
    SpyWave wave,
    double width,
    double height,
    double pitch,
  ) {
    final key = (wave, width, height, pitch);
    final field =
        _cache.remove(key) ??
        SpyWaveField._create(
          wave,
          (width / pitch).ceil(),
          (height / pitch).ceil(),
          width,
          height,
          pitch,
        );
    if (_cache.length >= _maxCached) _cache.remove(_cache.keys.first);
    return _cache[key] = field;
  }

  final int columns;
  final int rows;
  final double width;
  final double height;
  final double pitch;

  /// Độ đậm 0..1, xếp theo hàng.
  final Float32List values;

  double get ratio => width / height;
  double u(int gx) => (gx + 0.5) * pitch / width;
  double v(int gy) => (gy + 0.5) * pitch / height;

  /// Tính lại [values] cho giây thứ [t], [bass] từ 0 tới 1.
  void update(double t, double bass);
}

class _Ribbon extends SpyWaveField {
  _Ribbon(super.columns, super.rows, super.width, super.height, super.pitch);

  static const _bands = [
    (0.3, 0.1, 0.115, 1.15, 0.55, 0.6, 1.0),
    (0.8, 0.08, 0.09, 0.9, -0.4, 2.4, 0.62),
  ];

  @override
  void update(double t, double bass) {
    values.fillRange(0, values.length, 0);
    for (final (y, amplitude, thick, frequency, speed, phase, alpha)
        in _bands) {
      for (var gx = 0; gx < columns; gx++) {
        final th = 2 * math.pi * u(gx) * frequency;
        final mid =
            y +
            amplitude *
                (0.7 * math.sin(th + phase + t * speed) +
                    0.3 * math.sin(th * 2.6 - phase + t * speed * 1.7));
        final w =
            thick *
            (1 + bass * 0.35) *
            (0.75 + 0.35 * math.sin(th * 1.7 - t * 0.8 + phase));
        for (var gy = 0; gy < rows; gy++) {
          final d = (v(gy) - mid) / w;
          if (d * d > 4) continue;
          final s = math.exp(-d * d * 1.5) * 1.1 * alpha;
          final i = gy * columns + gx;
          if (s > values[i]) values[i] = s;
        }
      }
    }
  }
}

class _Rain extends SpyWaveField {
  _Rain(super.columns, super.rows, super.width, super.height, super.pitch);

  @override
  void update(double t, double bass) {
    for (var gx = 0; gx < columns; gx++) {
      final c = (u(gx) * ratio * 46).floorToDouble();
      final strength = _hash(c + 21);
      final speed = 0.16 + 0.3 * _hash(c);
      final length = (0.16 + 0.3 * _hash(c + 9)) * (1 + bass * 0.6);
      final offset = _hash(c + 4) - t * speed;
      final peak = strength < 0.3 ? 0.0 : 0.45 + 0.65 * strength;
      for (var gy = 0; gy < rows; gy++) {
        final tail = 1 - (1 - _fract(v(gy) * 0.8 + offset)) / length;
        values[gy * columns + gx] = tail > 0 ? tail * peak : 0;
      }
    }
  }
}

class _Ripple extends SpyWaveField {
  _Ripple(super.columns, super.rows, super.width, super.height, super.pitch) {
    for (var gy = 0, i = 0; gy < rows; gy++) {
      for (var gx = 0; gx < columns; gx++, i++) {
        final d = _distance(u(gx) - 0.66, v(gy) - 0.42);
        final e = _distance(u(gx) - 0.2, v(gy) - 0.95);
        _near[i] = d * 26;
        _nearFade[i] = math.exp(-d * 1.25) * 1.25;
        _far[i] = e * 30;
        _farFade[i] = math.exp(-e * 2.6) * 0.8;
      }
    }
  }

  late final Float32List _near = Float32List(values.length);
  late final Float32List _nearFade = Float32List(values.length);
  late final Float32List _far = Float32List(values.length);
  late final Float32List _farFade = Float32List(values.length);

  double _distance(double x, double y) =>
      math.sqrt(x * x * ratio * ratio + y * y * 2.25);

  @override
  void update(double t, double bass) {
    final lift = 0.55 + bass * 0.2;
    for (var i = 0; i < values.length; i++) {
      values[i] =
          _clamp01(lift + 0.5 * math.sin(_near[i] - t * 2.6)) * _nearFade[i] +
          (0.5 + 0.5 * math.sin(_far[i] - t * 2)) * _farFade[i];
    }
  }
}

class _Columns extends SpyWaveField {
  _Columns(super.columns, super.rows, super.width, super.height, super.pitch);

  @override
  void update(double t, double bass) {
    final count = math.max(1, (ratio * 17).round());
    for (var gx = 0; gx < columns; gx++) {
      final c = (u(gx) * count).floorToDouble();
      final gap = u(gx) * count - c > 0.74;
      final h =
          (0.1 +
              0.42 *
                  (math.sin(c * 0.55 + t * 1.5) * math.sin(c * 0.23 - t * 0.9))
                      .abs() +
              0.12 * math.sin(c * 1.7 + t * 3).abs()) *
          (1 + bass * 0.45);
      // Vạch đỉnh dày đúng một hạt ở mọi chiều cao khung.
      final cap = rows - 1 - ((h + 0.035) * rows).floor();
      for (var gy = 0; gy < rows; gy++) {
        final y = 1 - v(gy);
        values[gy * columns + gx] = gap
            ? 0
            : y < h
            ? 0.42 + 0.6 * (y / h)
            : gy == cap
            ? 1
            : 0;
      }
    }
  }
}

class _Radar extends SpyWaveField {
  _Radar(super.columns, super.rows, super.width, super.height, super.pitch) {
    for (var gy = 0, i = 0; gy < rows; gy++) {
      for (var gx = 0; gx < columns; gx++, i++) {
        final x = (u(gx) - 0.64) * ratio;
        final y = v(gy) - 0.47;
        final d = math.sqrt(x * x + y * y);
        _turn[i] = d > 0.78 ? -1 : _fract(math.atan2(y, x) / (2 * math.pi));
        _ring[i] = (_fract(d * 6.2) - 0.5).abs() < 0.05 ? 0.42 : 0;
        for (var b = 0; b < _blips; b++) {
          final angle = _hash(b + 2.0) * 2 * math.pi;
          final r = 0.16 + 0.5 * _hash(b + 12.0);
          final dx = x - r * math.cos(angle);
          final dy = y - r * math.sin(angle);
          if (dx * dx + dy * dy < 0.028 * 0.028) _blip[i] = b + 1;
        }
      }
    }
  }

  static const _blips = 7;

  /// Góc của ô theo phần vòng tròn, -1 là ngoài vùng quét.
  late final Float32List _turn = Float32List(values.length);
  late final Float32List _ring = Float32List(values.length);
  late final Uint8List _blip = Uint8List(values.length);

  @override
  void update(double t, double bass) {
    final sweep = t * 0.8 / (2 * math.pi);
    final blips = [
      0.0,
      for (var b = 0; b < _blips; b++)
        0.35 + 0.7 * math.pow(_fract(_hash(b + 2.0) - sweep), 2),
    ];
    for (var i = 0; i < values.length; i++) {
      final turn = _turn[i];
      if (turn < 0) {
        values[i] = 0;
        continue;
      }
      final a = _fract(turn - sweep);
      var s = a * a * a * a * a * (0.95 + bass * 0.2);
      if (_ring[i] > s) s = _ring[i] + bass * 0.2;
      final blip = blips[_blip[i]];
      values[i] = blip > s ? blip : s;
    }
  }
}

class _Dunes extends SpyWaveField {
  _Dunes(super.columns, super.rows, super.width, super.height, super.pitch);

  final Float64List _ridges = Float64List(5);

  @override
  void update(double t, double bass) {
    for (var gx = 0; gx < columns; gx++) {
      final x = u(gx) * ratio;
      for (var i = 0; i < 5; i++) {
        _ridges[i] =
            0.36 +
            i * 0.145 -
            bass * 0.03 +
            0.075 *
                math.sin(
                  x * (1.7 + i * 0.35) + i * 2.1 + t * (0.16 + i * 0.07),
                ) +
            0.03 * math.sin(x * 4.6 - i + t * 0.24);
      }
      for (var gy = 0; gy < rows; gy++) {
        final y = v(gy);
        var s = 0.0;
        for (var i = 4; i >= 0; i--) {
          if (y > _ridges[i]) {
            s = _clamp01(1.02 - (y - _ridges[i]) * (5.6 - i * 0.4));
            break;
          }
        }
        values[gy * columns + gx] = s;
      }
    }
  }
}

class _Fingerprint extends SpyWaveField {
  _Fingerprint(
    super.columns,
    super.rows,
    super.width,
    super.height,
    super.pitch,
  ) {
    for (var gy = 0, i = 0; gy < rows; gy++) {
      for (var gx = 0; gx < columns; gx++, i++) {
        final x = _x(gx);
        final y = _y(gy);
        final dy = y * 0.92 + 0.16 * x * x;
        _distance[i] = math.sqrt(x * x * 1.5625 + dy * dy);
        final a = math.atan2(y, x) * 2;
        _sin[i] = math.sin(a);
        _cos[i] = math.cos(a);
      }
    }
  }

  late final Float32List _distance = Float32List(values.length);
  late final Float32List _sin = Float32List(values.length);
  late final Float32List _cos = Float32List(values.length);

  double _x(int gx) => (u(gx) - 0.66) * ratio;
  double _y(int gy) => (v(gy) - 0.48) * 1.02;

  @override
  void update(double t, double bass) {
    final shiftSin = math.sin(t * 0.25);
    final shiftCos = math.cos(t * 0.25);
    final wobble = [
      for (var gx = 0; gx < columns; gx++)
        0.05 * math.sin(_x(gx) * 5 + t * 0.4),
    ];
    final cut = 0.34 - bass * 0.14;
    for (var gy = 0, i = 0; gy < rows; gy++) {
      final row = 0.045 * math.sin(_y(gy) * 7 - t * 0.3);
      for (var gx = 0; gx < columns; gx++, i++) {
        final d = _distance[i] + wobble[gx] + row;
        if (d >= 0.62) {
          values[i] = 0;
          continue;
        }
        final twist = _sin[i] * shiftCos + _cos[i] * shiftSin;
        final ridge = 0.5 + 0.5 * math.sin(d * 68 + twist * 1.7);
        values[i] = _clamp01((ridge - cut) * 1.7) * _clamp01((0.62 - d) * 5);
      }
    }
  }
}

class _Galaxy extends SpyWaveField {
  _Galaxy(super.columns, super.rows, super.width, super.height, super.pitch) {
    for (var gy = 0, i = 0; gy < rows; gy++) {
      for (var gx = 0; gx < columns; gx++, i++) {
        final x = (u(gx) - 0.63) * ratio;
        final y = (v(gy) - 0.46) * 1.75;
        final d = math.sqrt(x * x + y * y) + 0.001;
        _arm[i] = math.atan2(y, x) * 2 + math.log(d) * 5.2;
        _core[i] = math.exp(-d * d * 26) * 1.1;
        final star = _hash(
          (u(gx) * ratio * 120).floorToDouble() +
              (v(gy) * 120).floorToDouble() * 57,
        );
        _fade[i] = math.exp(-d * 1.45) * 1.12 * (0.72 + 0.5 * star);
      }
    }
  }

  late final Float32List _arm = Float32List(values.length);
  late final Float32List _core = Float32List(values.length);
  late final Float32List _fade = Float32List(values.length);

  @override
  void update(double t, double bass) {
    final glow = 1 + bass * 0.25;
    for (var i = 0; i < values.length; i++) {
      final k = 0.5 + 0.5 * math.sin(_arm[i] - t * 0.55);
      // k mũ 2,5 vẽ gần như k mũ 2,4 của mẫu mà không cần gọi pow.
      values[i] = (_core[i] + k * k * math.sqrt(k) * _fade[i]) * glow;
    }
  }
}
