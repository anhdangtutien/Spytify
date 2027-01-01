import 'dart:math' as math;
import 'dart:ui';

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/vesper_outfit.dart';

/// Nét mặt của Vesper-07.
enum VesperMood {
  calm(mouth: 0),
  surprised(eye: 1.22, take: 1, hold: 1.1, mouth: 3, blush: 0.2),
  happy(arc: true, tilt: 4, take: 0.6, hold: 1.9, mouth: 2, blush: 0.8),
  wink(tilt: 7, take: 0.5, hold: 1.5, mouth: 5, blush: 0.6),
  cool(eye: 0.62, tilt: -5, take: 0.3, hold: 1.8, mouth: 0),
  shy(eye: 0.8, tilt: -7, take: 0.4, hold: 1.9, mouth: 4, blush: 1),

  /// Giơ hai ngón và lè lưỡi, bản nửa người có ảnh vẽ riêng.
  pose(take: 1, hold: 2.4, mouth: 2, blush: 0.4),
  groove(take: 0.3, mouth: 2, blush: 0.4),
  thinking(eye: 0.9, tilt: 6, take: 0.3, mouth: 4),
  sleepy(eye: 0.16, tilt: 6, mouth: 0, blush: 0.2),
  annoyed(eye: 0.6, tilt: -3, take: 0.8, hold: 1.7, mouth: 4, blush: 0.5);

  const VesperMood({
    this.eye = 1,
    this.arc = false,
    this.tilt = 0,
    this.take = 0,
    this.hold = 0,
    required this.mouth,
    this.blush = 0,
  });

  /// Độ mở mắt, 1 là bình thường.
  final double eye;

  /// Mắt cười cong.
  final bool arc;
  final double tilt;

  /// Độ nảy khi đổi sang nét mặt này.
  final double take;

  /// Giữ bao nhiêu giây rồi trở về bình thường.
  final double hold;
  final int mouth;
  final double blush;
}

/// Chỗ người dùng chạm vào.
enum VesperZone { face, hat, hair, coat, tape, shorts, shoes }

/// Lò xo tắt dần, nên mọi chuyển động đều có đà rồi mới đứng lại.
class _Spring {
  _Spring(this.k, this.d, [this.x = 0]);

  final double k;
  final double d;
  double x;
  double v = 0;

  double step(double target, double dt) {
    v += ((target - x) * k - v * d) * dt;
    return x += v * dt;
  }
}

/// Bộ chuyển động của Vesper-07: cảm xúc, ánh nhìn, câu thoại và phản ứng khi
/// được chạm. Không dính tới giao diện nên kiểm tra được bằng test thường.
class VesperRig {
  static const _squint = 0.11;
  static const _sleepAfter = 14.0;
  static const _letter = 0.042;
  static const _tempo = 84 / 60;

  /// Chờ khung đổi cỡ gần xong rồi mới tạo dáng.
  static const _poseAfter = 0.2;
  static const _poseFade = 0.12;

  /// Lúc nghĩ thì cứ [_ponder] giây lại liếc sang bên kia một lúc.
  static const _ponder = 4.4;
  static const _glanceAt = 2.6;

  VesperOutfit outfit = VesperOutfit.spy;
  double t = 0;
  VesperMood mood = VesperMood.calm;

  /// Đã giữ nét mặt hiện tại bao lâu.
  double since = 0;
  bool dancing = false;
  bool thinking = false;

  /// Ngủ hay thức theo ý bên ngoài. Null thì để yên một lúc là tự ngủ.
  bool? sleeping;

  /// Máy bật giảm chuyển động: vẫn đổi nét mặt, nhưng không lắc và nảy.
  bool still = false;

  /// Câu đang nói, null khi im lặng.
  String? line;

  Offset look = Offset.zero;
  Offset? drag;

  (VesperMood, double)? _next;
  final List<(VesperMood, double)> _queue = [];
  final List<double> _taps = [];
  final Map<VesperZone, int> _said = {};
  int _faceTaps = 0;
  double _lastInput = 0;
  double _blinkAt = 2;
  double _beat = 0;
  double _talkFrom = 0;
  double _talkUntil = 0;
  double _hideAt = 0;
  double _pose = 0;
  double _think = 0;
  bool _glance = false;
  (String, double)? _later;

  final _eyeX = _Spring(420, 34);
  final _eyeY = _Spring(420, 34);
  final _headX = _Spring(60, 11);
  final _headY = _Spring(60, 11);
  final _tilt = _Spring(80, 10);
  final _squash = _Spring(230, 13);
  final _lid = _Spring(520, 38, 1);
  final _lean = _Spring(60, 9);
  final _blush = _Spring(260, 20);
  final _rise = _Spring(95, 12.5);
  final _hop = _Spring(230, 15);

  Offset get eyes => Offset(_eyeX.x, _eyeY.x);
  Offset get shift => Offset(
    (_headX.x * 0.55).clamp(-26.0, 26.0),
    (_headY.x * 0.6).clamp(-16.0, 20.0),
  );

  /// Độ nghiêng đầu, tính bằng độ.
  double get nod => (_tilt.x * 0.5).clamp(-9.0, 9.0);
  double get squash => _squash.x.clamp(-0.09, 0.09);
  double get lean => _lean.x;
  double get blush => _blush.x.clamp(0.0, 1.0);

  /// 1 là còn nằm dưới khung, 0 là đã đứng vào chỗ.
  double get rise => _rise.x;
  double get hop => math.max(0, _hop.x);
  double get step => dancing && !still ? math.sin(_beat * math.pi) : 0;

  /// Nhịp trống, 1 ở đầu phách rồi tắt dần.
  double get pulse =>
      dancing && !still ? math.pow(1 - _beat % 1, 3).toDouble() : 0;

  /// 1 là đang tạo dáng, 0 là dáng thường.
  double get posing => _pose;

  /// 1 là đang chống cằm suy nghĩ, 0 là dáng thường.
  double get pondering => _think;

  /// Đang nghĩ và liếc sang bên kia.
  bool get glancing => _glance;

  bool get asleep => mood == VesperMood.sleepy;

  /// Đang dỗi vì bị chọc nhiều.
  bool get sulking =>
      mood == VesperMood.annoyed || _next?.$1 == VesperMood.annoyed;

  /// Đang nhún nhạc thì chỉ thỉnh thoảng mới híp mắt, để còn thấy ánh nhìn.
  bool get arcEyes =>
      mood.arc || (mood == VesperMood.groove && _beat % 16 >= 12);
  bool get blinking => t > _blinkAt;
  bool get winking => mood == VesperMood.wink;

  /// 0 là mở, 6 là khép.
  int get lid {
    final open = _lid.x;
    if (open < 0.24) return 6;
    return ((1 - math.min(1, open)) * 6.4).round().clamp(0, 6);
  }

  int get mouth {
    if (t < _talkUntil) {
      final text = line;
      final at = ((t - _talkFrom) / _letter).floor();
      if (text != null && at >= 0 && at < text.length && text[at] == ' ') {
        return 0;
      }
      return const [1, 3, 1, 2][((t - _talkFrom) / 0.11).floor() % 4];
    }
    if (mood == VesperMood.groove && !arcEyes) return 0;
    return mood.mouth;
  }

  void say(String text) {
    line = text;
    _talkFrom = t;
    _talkUntil = t + text.length * _letter;
    _hideAt = _talkUntil + 2.6;
  }

  /// Mấp máy môi khi tin nhắn mới hiện trong khung trò chuyện.
  void mumble() {
    _talkFrom = t;
    _talkUntil = math.max(_talkUntil, t + 1.6);
  }

  /// Bật lên từ dưới khung, ngạc nhiên, nháy mắt rồi chào.
  void enter() {
    _lastInput = t;
    if (!still) {
      _rise.x = 1;
      _squash.x = 0.09;
    }
    _act(VesperMood.surprised, [(VesperMood.wink, 0.8)]);
    _later = (
      outfit == VesperOutfit.casual
          ? tr(
              'Ơ, chào cậu. Nay tớ mặc đồ ở nhà.',
              'Oh, hi. I dressed down today.',
            )
          : tr(
              'Vesper-07 đây. Tối nay nghe gì?',
              'Vesper-07 here. What are we playing?',
            ),
      t + 0.5,
    );
  }

  /// Nháy mắt rồi cười, khi con trỏ vừa tới.
  void greet() {
    _lastInput = t;
    _act(VesperMood.wink, [(VesperMood.happy, 1.2)]);
  }

  /// Giơ hai ngón, lè lưỡi một lúc rồi trở về như cũ.
  void pose() {
    _lastInput = t;
    // Bỏ câu đang nói để bong bóng không che mặt.
    _later = null;
    line = null;
    _talkUntil = t;
    _queue.clear();
    _next = (VesperMood.pose, t + _poseAfter);
  }

  void lookAt(Offset at) {
    _wake();
    look = Offset(at.dx.clamp(-1.0, 1.0), at.dy.clamp(-1.0, 1.0));
  }

  bool _wake() {
    final slept = asleep;
    _lastInput = t;
    if (slept) {
      _act(VesperMood.surprised, [(VesperMood.happy, 0.9)]);
      say(tr('Hả? Tớ có ngủ đâu!', "Huh? I wasn't sleeping!"));
    }
    return slept;
  }

  void tap(VesperZone zone) {
    if (_wake()) return;
    // Đang dỗi thì chọc thêm cũng không đổi.
    if (sulking) return;
    _later = null;
    _taps
      ..removeWhere((at) => t - at > 2.6)
      ..add(t);
    if (_taps.length >= 5) {
      _taps.clear();
      _act(VesperMood.annoyed, [(VesperMood.happy, 1.8)]);
      _headX.v += 160;
      say(
        tr(
          'Chọc hoài! Dỗi luôn… mà thôi, tha cho đó.',
          "Stop poking! I'm sulking… fine, you're forgiven.",
        ),
      );
      return;
    }
    switch (zone) {
      case VesperZone.hat:
        _act(VesperMood.surprised, [(VesperMood.cool, 1)]);
      case VesperZone.hair:
        _act(VesperMood.shy);
      case VesperZone.coat:
        _act(VesperMood.cool);
        _squash.v += 1.6;
        _lean.v += 26;
      case VesperZone.tape:
        _act(VesperMood.happy);
        _squash.v += 1.6;
      case VesperZone.shorts when outfit == VesperOutfit.casual:
        _act(VesperMood.annoyed);
        _headX.v += 120;
      case VesperZone.shorts:
        _act(VesperMood.shy, [(VesperMood.wink, 1.2)]);
        _lean.v += 40;
      case VesperZone.shoes:
        _act(VesperMood.happy);
        if (!still) _hop.v += 26;
      case VesperZone.face:
        _act(
          const [
            VesperMood.wink,
            VesperMood.shy,
            VesperMood.happy,
          ][_faceTaps++ % 3],
        );
    }
    final lines = outfit == VesperOutfit.casual
        ? _casualLines(zone)
        : _lines(zone);
    final n = _said[zone] ?? 0;
    _said[zone] = n + 1;
    say(lines[n % lines.length]);
  }

  static List<String> _lines(VesperZone zone) => switch (zone) {
    VesperZone.face => [
      tr('Bắt được cậu nhìn tớ rồi nha.', 'Caught you looking at me.'),
      tr('Nhìn gần vậy, ngại đó.', "That close? I'm getting shy."),
      tr('Hì hì, bài này hợp cậu ghê.', 'Hehe, this song suits you.'),
    ],
    VesperZone.hat => [
      tr(
        'Đừng đụng mũ, tín hiệu đang mạnh!',
        'Not the hat, the signal is strong!',
      ),
      tr('Sticker này hiếm lắm đó.', 'This sticker is a rare one.'),
    ],
    VesperZone.hair => [
      tr('Ê, tóc mới chải mà.', 'Hey, I just brushed that.'),
      tr('Cọng tóc này bắt sóng được đó.', 'This strand picks up radio.'),
    ],
    VesperZone.coat => [
      tr('Áo này giấu 14 cuộn băng.', 'This coat hides 14 tapes.'),
      tr('Cẩn thận, dây đang cắm điện.', 'Careful, those wires are live.'),
    ],
    VesperZone.tape => [
      tr(
        'Cuộn này là hàng tuyển, nghe thử không?',
        'This tape is a good one. Want to hear it?',
      ),
    ],
    VesperZone.shorts => [
      tr(
        'Quần túi hộp đó, nhét được mấy cuộn băng.',
        'Cargo pockets. They fit a few tapes.',
      ),
      tr(
        'Chỗ này để giấu đồ nghề, không phải để chọc!',
        'That is for hiding tools, not for poking!',
      ),
    ],
    VesperZone.shoes => [
      tr('Giày này chạy trốn nhanh lắm.', 'These shoes are made for escapes.'),
      tr('Nhảy một cái nè!', 'Watch me jump!'),
    ],
  };

  static List<String> _casualLines(VesperZone zone) => switch (zone) {
    VesperZone.face => [
      tr('G-gần quá rồi đó.', "Th-that's too close."),
      tr('Đừng nhìn tớ hoài mà.', 'Stop staring at me.'),
    ],
    VesperZone.hat => [
      tr('Để tớ trốn một chút.', 'Let me hide for a second.'),
      tr('Ghim này tớ tự chọn đó.', 'I picked these pins myself.'),
    ],
    VesperZone.hair => [tr('Ưm… xoa nhẹ thôi nha.', 'Mm… gently, please.')],
    VesperZone.shorts => [
      tr('Ê, đừng chọc. Chọn nhạc đi!', 'Hey, no poking. Pick a song!'),
      tr('Chỗ này không có nút Phát đâu.', "There's no play button here."),
    ],
    VesperZone.coat => [
      tr('Hoodie này mềm lắm.', 'This hoodie is really soft.'),
      tr('Đừng kéo dây áo tớ.', "Don't pull my strings."),
    ],
    VesperZone.tape => [
      tr(
        'Trong túi là cuộn băng tớ thích nhất.',
        'My favourite tape is in this bag.',
      ),
    ],
    VesperZone.shoes => [
      tr('Dây giày hồng… hợp không?', 'Pink laces… do they suit me?'),
    ],
  };

  /// Nheo mắt lấy đà, đổi nét mặt, rồi mới bật ra.
  void _go(VesperMood next) => _next = (next, t + _squint);

  void _act(VesperMood first, [List<(VesperMood, double)> then = const []]) {
    _queue
      ..clear()
      ..addAll([for (final (m, after) in then) (m, t + _squint + after)]);
    _go(first);
  }

  void frame(double dt) {
    // Bước nhỏ cố định để lò xo ổn định trên máy chậm.
    var left = dt.clamp(0.0, 0.1);
    while (left > 1e-6) {
      final h = math.min(left, 1 / 120);
      _step(h);
      left -= h;
    }
  }

  VesperMood get _rest => thinking
      ? VesperMood.thinking
      : sleeping ?? false
      ? VesperMood.sleepy
      : dancing
      ? VesperMood.groove
      : VesperMood.calm;

  void _step(double h) {
    t += h;
    since += h;
    if (dancing) _beat += h * _tempo;
    // Đang có nhạc hoặc đang nghĩ thì chưa tính là để yên.
    if (dancing || thinking) _lastInput = math.max(_lastInput, t - 4.5);
    if (line != null && t > _hideAt) line = null;
    if (_later case (final text, final at) when t >= at) {
      _later = null;
      say(text);
    }
    if (_next case (final next, final at)) {
      if (t >= at) {
        mood = next;
        since = 0;
        _next = null;
        if (!still) _squash.v -= 2.3 * next.take;
      }
    } else if (_queue.isNotEmpty) {
      if (t >= _queue.first.$2) _go(_queue.removeAt(0).$1);
    } else {
      final rest = _rest;
      final passing = mood.hold > 0;
      if (mood != rest &&
          (passing
              ? since > mood.hold
              : !asleep || rest != VesperMood.calm || sleeping == false)) {
        _go(rest);
      } else if (sleeping == null &&
          mood == VesperMood.calm &&
          t - _lastInput > _sleepAfter) {
        _go(VesperMood.sleepy);
      }
    }

    final squint = _next != null ? 1.0 : 0.0;
    final move = still ? 0.0 : 1.0;
    final sway =
        move * (dancing ? math.sin(_beat * math.pi) : math.sin(t * 0.9) * 0.25);
    final glance =
        mood == VesperMood.thinking && !still && since % _ponder > _glanceAt;
    // Đổi hướng nhìn trong lúc chớp mắt, nên không thấy tròng mắt nhảy.
    if (glance != _glance && t < _blinkAt) _blinkAt = t;
    var blink = 1.0;
    if (t > _blinkAt) {
      final p = (t - _blinkAt) / 0.17;
      if (p < 1) {
        blink = (p * 2 - 1).abs();
      } else {
        _glance = glance;
        _blinkAt = t + 1.6 + (math.sin(t * 91.7) + 1) * 1.8;
      }
    }
    // Lâu không ai động vào thì tự nhìn quanh.
    final idle = t - _lastInput > 4 && !still;
    final to = switch (mood) {
      VesperMood.shy => const Offset(-0.8, 0.6),
      VesperMood.thinking => Offset(_glance ? -0.6 : 0.6, -0.9),
      VesperMood.annoyed => const Offset(-0.9, 0),
      VesperMood.sleepy => const Offset(0, 0.5),
      _ when idle => Offset(
        (math.sin(t * 0.37) * 1.7).clamp(-0.7, 0.7),
        math.sin(t * 0.23) * 0.2,
      ),
      _ => look,
    };
    final pull = drag ?? Offset.zero;
    _eyeX.step(to.dx * 12, h);
    _eyeY.step(to.dy * 7, h);
    _headX.step((to.dx * 15 + pull.dx * 70) * move, h);
    _headY.step(
      (to.dy * 11 + pull.dy * 34 + pulse * 13) * move +
          (asleep ? 16 + math.sin(t * 1.4) * 9 * move : 0),
      h,
    );
    _tilt.step(
      mood.tilt +
          (to.dx * 2.2 + pull.dx * 15) * move +
          sway * (dancing ? 4 : 1),
      h,
    );
    _squash.step(squint * 0.05 * move + pulse * 0.022, h);
    _lid.step(math.max(0.04, mood.eye * blink * (1 - 0.75 * squint)), h);
    _lean.step(
      (to.dx * 1.1 + pull.dx * 5) * move + sway * (dancing ? 1.4 : 0.3),
      h,
    );
    _blush.step(mood.blush, h);
    _pose = (_pose + (mood == VesperMood.pose ? h : -h) / _poseFade).clamp(
      0.0,
      1.0,
    );
    _think = (_think + (mood == VesperMood.thinking ? h : -h) / _poseFade)
        .clamp(0.0, 1.0);
    _rise.step(0, h);
    _hop.step(0, h);
  }
}
