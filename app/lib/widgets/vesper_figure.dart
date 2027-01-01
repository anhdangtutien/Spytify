import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:spytify_ferrum/state/vesper_outfit.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/vesper_casual.dart';
import 'package:spytify_ferrum/widgets/vesper_chibi.dart' as toy;
import 'package:spytify_ferrum/widgets/vesper_rig.dart';

class _VesperArt {
  const _VesperArt(
    this.head,
    this.body,
    this.atlas,
    this.torso,
    this.arms,
    this.pose,
    this.thinking,
  );

  final ui.Image head;
  final ui.Image body;
  final ui.Image atlas;

  /// Thân cả người, hai tay nằm lớp riêng phía sau để đung đưa.
  final ui.Image torso;
  final ui.Image arms;

  /// Nửa người lúc giơ hai ngón, vẽ liền một lớp, đầu trùng chỗ với [head].
  final ui.Image pose;

  /// Nửa người lúc chống cằm suy nghĩ. Dưới hình là ba hàng mắt: liếc sang bên
  /// kia, khép hờ và nhắm, mỗi hàng hai ô cho hai mắt.
  final ui.Image thinking;

  static Future<_VesperArt>? _loading;

  static Future<_VesperArt> load() => _loading ??= () async {
    Future<ui.Image> read(String name) async {
      final data = await rootBundle.load('assets/vesper/$name.webp');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      return (await codec.getNextFrame()).image;
    }

    final all = await Future.wait([
      for (final name in [
        'head',
        'body',
        'atlas',
        'torso',
        'arms',
        'pose',
        'thinking',
      ])
        read(name),
    ]);
    return _VesperArt(all[0], all[1], all[2], all[3], all[4], all[5], all[6]);
  }();
}

/// Vesper-07 trên nền chấm hạt, từ ngực trở lên hoặc cả người khi [fullBody].
/// Bật lên chào khi mở, nhìn theo con trỏ, lắc theo nhạc, và mỗi chỗ được chạm
/// có một phản ứng cùng câu thoại riêng.
class VesperFigure extends StatefulWidget {
  const VesperFigure({
    super.key,
    this.outfit = VesperOutfit.spy,
    this.lost = false,
    this.thinking = false,
    this.dancing = false,
    this.fullBody = false,
    this.quiet = false,
    this.poses = 0,
    this.chibi = false,
  }) : crop = null,
       sleeping = false,
       greeting = false,
       still = false;

  /// Chỉ Vesper trên nền trong suốt, không nhận chạm và không nói, để đặt trong
  /// nút trên Sóng.
  const VesperFigure.cutout({
    super.key,
    required this.crop,
    this.outfit = VesperOutfit.spy,
    this.lost = false,
    this.thinking = false,
    this.dancing = false,
    this.sleeping = false,
    this.greeting = false,
    this.still = false,
    this.poses = 0,
  }) : chibi = false,
       fullBody = crop == toy.VesperCrop.full,
       quiet = true;

  final VesperOutfit outfit;

  /// Vesper vừa không trả lời được.
  final bool lost;
  final bool thinking;
  final bool dancing;
  final bool fullBody;

  /// Khung đang thu nhỏ, không đủ chỗ cho bong bóng thoại.
  final bool quiet;

  /// Tăng lên một thì Vesper tạo dáng một lần.
  final int poses;

  /// Vẽ Vesper bản chibi trên cùng nền và cùng câu thoại.
  final bool chibi;

  /// Phần được vẽ khi không có nền, null là bản đủ nền.
  final toy.VesperCrop? crop;
  final bool sleeping;

  /// Con trỏ đang ở trên nút.
  final bool greeting;

  /// Giữ yên hình, chỉ đổi dáng.
  final bool still;

  @override
  State<VesperFigure> createState() => _VesperFigureState();
}

class _VesperFigureState extends State<VesperFigure>
    with SingleTickerProviderStateMixin {
  Ticker? _ticker;

  /// Bản không nền nằm trên Trang chủ, nên chạy bằng [Timer] như chibi để app
  /// không phải dựng lại mọi khung hình.
  Timer? _timer;
  static const _beat = Duration(milliseconds: 40);
  double _settleAt = 0;
  final _chibiMood = ValueNotifier(toy.VesperMood.idle);
  final _rig = VesperRig();
  final _frame = ValueNotifier(0);
  final _line = ValueNotifier<String?>(null);
  final List<(Offset, double)> _waves = [];
  _VesperArt? _art;

  /// Chỉ có khi đang mặc bộ casual và đã nạp xong.
  VesperCasual? _casual;
  bool _sulked = false;
  Offset _dragFrom = Offset.zero;
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    _rig
      ..thinking = widget.thinking
      ..dancing = widget.dancing;
    if (widget.crop != null) _rig.sleeping = widget.sleeping;
    _dress();
    if (widget.crop == null) _ticker = createTicker(_tick)..start();
  }

  /// Khi phải đứng yên thì chạy tới lúc đổi dáng xong rồi dừng hẳn.
  void _wake() {
    if (widget.crop == null) return;
    _settleAt = _rig.t + 3;
    if (_timer?.isActive ?? false) return;
    _timer = Timer.periodic(_beat, (timer) {
      _advance(_beat.inMilliseconds / 1000);
      if (_rig.still && _rig.t > _settleAt && !_rig.blinking) timer.cancel();
    });
  }

  /// Nạp hình của bộ đang mặc rồi cho Vesper bật lên chào.
  void _dress() {
    final outfit = widget.outfit;
    _casual?.dispose();
    _casual = null;
    if (widget.chibi) {
      _rig
        ..outfit = outfit
        ..enter();
      return;
    }
    bool worn() => mounted && !widget.chibi && widget.outfit == outfit;
    void wearSpy() => unawaited(
      _VesperArt.load().then((art) {
        if (!mounted || widget.chibi || _casual != null) return;
        setState(() => _art = art);
        _rig
          ..outfit = VesperOutfit.spy
          ..enter();
        _wake();
      }, onError: (Object _) {}),
    );
    if (outfit == VesperOutfit.spy) return wearSpy();
    unawaited(
      VesperCasual.load().then((casual) {
        if (!worn()) return casual.dispose();
        setState(() => _casual = casual);
        _rig
          ..outfit = outfit
          ..enter();
        _wake();
        // Không đọc được hình thì vẫn có Vesper bộ điệp viên.
      }, onError: (Object _) => worn() ? wearSpy() : null),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _hold();
  }

  void _hold() {
    _rig.still = widget.still || MediaQuery.disableAnimationsOf(context);
    _wake();
  }

  @override
  void didUpdateWidget(VesperFigure old) {
    super.didUpdateWidget(old);
    _hold();
    if (widget.crop != null) _rig.sleeping = widget.sleeping;
    if (widget.greeting && !old.greeting) {
      _rig.greet();
      _casual?.play('greeting');
    }
    _rig
      ..thinking = widget.thinking
      ..dancing = widget.dancing;
    if (old.outfit != widget.outfit || old.chibi != widget.chibi) _dress();
    if (old.thinking && !widget.thinking) {
      _rig.mumble();
      if (!widget.lost) _casual?.play('talking');
    }
    if (!old.lost && widget.lost) _casual?.play('confused');
    if (old.poses != widget.poses) {
      _rig.pose();
      _casual?.play('found');
    }
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _timer?.cancel();
    _chibiMood.dispose();
    _casual?.dispose();
    _frame.dispose();
    _line.dispose();
    super.dispose();
  }

  void _tick(Duration now) {
    _advance((now - _last).inMicroseconds / 1e6);
    _last = now;
  }

  void _advance(double dt) {
    _rig.frame(dt);
    _casual?.frame(_rig, dt);
    _chibiMood.value = _asChibi;
    _waves.removeWhere((w) => _rig.t - w.$2 > _Stage.waveLife);
    _line.value = _rig.line;
    _frame.value++;
  }

  /// Dáng chibi gần nhất với nét mặt đang có.
  toy.VesperMood get _asChibi => switch (_rig.mood) {
    VesperMood.calm ||
    VesperMood.groove when widget.lost => toy.VesperMood.confused,
    VesperMood.calm => toy.VesperMood.idle,
    VesperMood.groove => toy.VesperMood.music,
    VesperMood.thinking || VesperMood.shy => toy.VesperMood.thinking,
    VesperMood.sleepy => toy.VesperMood.sleep,
    VesperMood.annoyed => toy.VesperMood.annoyed,
    VesperMood.happy || VesperMood.pose => toy.VesperMood.found,
    VesperMood.surprised ||
    VesperMood.wink ||
    VesperMood.cool => toy.VesperMood.greeting,
  };

  void _look(Offset local) {
    final size = context.size;
    if (size == null || size.isEmpty) return;
    final face = _stage(size).face;
    _rig.lookAt(
      Offset(
        (local.dx - face.dx) / (size.width / 2),
        (local.dy - face.dy) / (size.height / 2),
      ),
    );
  }

  void _tap(TapUpDetails tap) {
    final size = context.size;
    if (size == null || size.isEmpty) return;
    final at = tap.localPosition;
    if (!_rig.still) _waves.add((at, _rig.t));
    if (_waves.length > 4) _waves.removeAt(0);
    final zone = _stage(size).zoneAt(at);
    if (zone == null) return _look(at);
    final sulking = _rig.sulking;
    _rig.tap(zone);
    if (sulking) return;
    if (zone == VesperZone.shorts) {
      _casual?.play('annoyed');
      return;
    }
    if (_rig.sulking) {
      _casual?.play(_sulked ? 'annoyed' : 'tap_many');
      _sulked = !_sulked;
      return;
    }
    _casual?.play(switch (zone) {
      VesperZone.face => 'tap_face',
      VesperZone.hat => 'tap_hat',
      VesperZone.hair => 'tap_hair',
      VesperZone.coat => 'tap_top',
      VesperZone.tape => 'tap_bag',
      VesperZone.shoes => 'tap_shoes',
      VesperZone.shorts => 'annoyed',
    });
  }

  _Stage _stage(Size size) => widget.chibi
      ? _ChibiStage(size, widget.fullBody, widget.outfit)
      : _casual == null
      ? _Stage(size, widget.fullBody)
      : _CasualStage(size, widget.fullBody);

  Widget _chibi() => LayoutBuilder(
    builder: (context, box) {
      final stage = _ChibiStage(box.biggest, widget.fullBody, widget.outfit);
      return ClipRect(
        child: Stack(
          children: [
            if (widget.fullBody)
              Positioned.fromRect(
                rect: Rect.fromCenter(
                  center: stage.origin + const Offset(1020, 1945) * stage.scale,
                  width: 620 * stage.scale,
                  height: 70 * stage.scale,
                ),
                child: const DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: OvalBorder(),
                    color: Color(0x40000000),
                  ),
                ),
              ),
            Positioned.fromRect(
              rect: stage.figure,
              child: AnimatedBuilder(
                animation: _frame,
                builder: (context, child) => Transform.translate(
                  offset: Offset(0, _rig.rise * box.maxHeight),
                  child: child,
                ),
                child: ValueListenableBuilder(
                  valueListenable: _chibiMood,
                  builder: (context, mood, _) => toy.VesperChibi(
                    mood: mood,
                    outfit: widget.outfit,
                    crop: stage.crop,
                    size: stage.figure.size,
                    still: _rig.still,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final painted = RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _VesperPainter(
          widget.chibi ? null : _art,
          _casual,
          _rig,
          _waves,
          _frame,
          fullBody: widget.fullBody,
          wordmark: !widget.quiet,
          crop: widget.crop,
        ),
      ),
    );
    if (widget.crop != null) return painted;
    return MouseRegion(
      onHover: (e) => _look(e.localPosition),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: _tap,
        onPanStart: (d) => _dragFrom = d.localPosition,
        onPanUpdate: (d) {
          final by = (d.localPosition - _dragFrom) / 170;
          _look(d.localPosition);
          _rig.drag = Offset(by.dx.clamp(-1.0, 1.0), by.dy.clamp(-1.0, 1.0));
        },
        onPanEnd: (_) => _rig.drag = null,
        onPanCancel: () => _rig.drag = null,
        child: Stack(
          fit: StackFit.expand,
          children: [
            painted,
            if (widget.chibi) IgnorePointer(child: _chibi()),
            if (!widget.quiet)
              LayoutBuilder(
                builder: (context, box) => Stack(
                  children: [
                    Positioned(
                      left: 14,
                      top: 62,
                      width: widget.fullBody
                          ? _stage(box.biggest).left - 22
                          : math.min(270, box.maxWidth * 0.62),
                      child: IgnorePointer(
                        child: ValueListenableBuilder(
                          valueListenable: _line,
                          builder: (context, line, _) => _Speech(line),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Vị trí chibi trong khung trò chuyện, tính theo ảnh gốc 2048.
class _ChibiStage extends _Stage {
  _ChibiStage(Size size, bool full, this.outfit)
    : super.at(
        size,
        full,
        full
            ? math.min(
                size.width * 0.46 / 1000,
                (size.height - _Stage._fullTop) / 1880,
              )
            : math.min(
                size.width / _bust.width,
                (size.height - _Stage._halfTop(size)) / (_bust.bottom - 90),
              ),
      );

  static final _bust = toy.VesperCrop.half.rect;
  final VesperOutfit outfit;

  toy.VesperCrop get crop => full ? toy.VesperCrop.full : toy.VesperCrop.half;

  @override
  Offset get origin => full
      ? Offset(
          size.width * 0.66 - 1020 * scale,
          size.height - 14 - 1960 * scale,
        )
      : Offset(
          size.width * (size.width > size.height * 1.5 ? 0.6 : 0.5) -
              1020 * scale,
          size.height - _bust.bottom * scale,
        );

  /// Chỗ đặt hình trong khung.
  Rect get figure =>
      (origin + crop.rect.topLeft * scale) & (crop.rect.size * scale);

  @override
  double get left => origin.dx + 520 * scale;

  @override
  Offset get face => origin + const Offset(1020, 800) * scale;

  @override
  VesperZone? zoneAt(Offset local) {
    final at = (local - origin) / scale;
    if (at.dx < 560 || at.dx > 1500 || at.dy < 100 || at.dy > 1960) return null;
    if (at.dy < 520 && at.dx < 1060) return VesperZone.hat;
    if (at.dy < 1000) {
      return at.dy > 600 && at.dx > 780 && at.dx < 1270
          ? VesperZone.face
          : VesperZone.hair;
    }
    final casual = outfit == VesperOutfit.casual;
    final tapes = casual
        ? const [Offset(1205, 1430)]
        : const [Offset(870, 1280), Offset(1180, 1260)];
    if (tapes.any((tape) => (at - tape).distance < (casual ? 130 : 90))) {
      return VesperZone.tape;
    }
    if (at.dy < 1400) return VesperZone.coat;
    if (at.dy > 1740) return VesperZone.shoes;
    return VesperZone.shorts;
  }
}

/// Vị trí khi không có nền: phần cần thấy nằm vừa khung, chạm đáy khung.
class _CutoutStage extends _Stage {
  _CutoutStage._(Size size, bool full, this.view)
    : super.at(
        size,
        full,
        math.min(size.width / view.width, size.height / view.height),
      );

  factory _CutoutStage(
    Size size,
    toy.VesperCrop crop, {
    required bool casual,
  }) => _CutoutStage._(size, crop == toy.VesperCrop.full, switch (crop) {
    toy.VesperCrop.full => casual ? _CasualStage._whole : _Stage._fullView,
    toy.VesperCrop.half =>
      casual
          ? const Rect.fromLTRB(212, 48, 512, 350)
          : const Rect.fromLTRB(80, 90, 1560, 1700),
    toy.VesperCrop.face =>
      casual
          ? const Rect.fromLTRB(277, 150, 447, 320)
          : const Rect.fromLTRB(280, 400, 1320, 1440),
  });

  final Rect view;

  @override
  Offset get origin => Offset(
    size.width / 2 - view.center.dx * scale,
    size.height - view.bottom * scale,
  );
}

/// Bong bóng thoại viền mực, đuôi hướng về phía nhân vật.
class _Speech extends StatefulWidget {
  const _Speech(this.line);

  final String? line;

  @override
  State<_Speech> createState() => _SpeechState();
}

class _SpeechState extends State<_Speech> {
  /// Giữ câu cũ trong lúc bong bóng mờ đi.
  late String _shown = widget.line ?? '';

  @override
  void didUpdateWidget(_Speech old) {
    super.didUpdateWidget(old);
    _shown = widget.line ?? _shown;
  }

  @override
  Widget build(BuildContext context) {
    final open = widget.line != null;
    final still = MediaQuery.disableAnimationsOf(context);
    return AnimatedOpacity(
      opacity: open ? 1 : 0,
      duration: const Duration(milliseconds: 160),
      child: AnimatedScale(
        scale: open || still ? 1 : 0.8,
        alignment: Alignment.bottomRight,
        duration: const Duration(milliseconds: 260),
        curve: open ? Curves.easeOutBack : Curves.easeIn,
        child: Align(
          alignment: Alignment.topLeft,
          child: Semantics(
            liveRegion: true,
            excludeSemantics: !open,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: const Color(0xFF0B0B0B), width: 2.5),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(20),
                  topRight: Radius.circular(20),
                  bottomLeft: Radius.circular(20),
                  bottomRight: Radius.circular(4),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Text(
                  _shown,
                  style: const TextStyle(
                    fontSize: 15,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF0B0B0B),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Vị trí bộ casual. Cả người và nửa người dùng chung một ảnh.
class _CasualStage extends _Stage {
  _CasualStage(Size size, bool full)
    : super.at(
        size,
        full,
        full
            ? math.min(
                size.width / _whole.width,
                (size.height - _Stage._fullTop) / _whole.height,
              )
            // Khung cao và hẹp thì phóng to, để không thấy chân cụt.
            : math.max(
                math.min(
                  size.width / _bust.width,
                  (size.height - _Stage._halfTop(size)) /
                      (265 + 185 * _Stage._room(size)),
                ),
                (size.height - _Stage._halfTop(size)) / 1100,
              ),
      );

  static const _whole = Rect.fromLTRB(205, 48, 525, 1256);
  static const _bust = Rect.fromLTRB(212, 48, 512, 500);

  @override
  Offset get origin => full
      ? Offset(
          size.width * 0.62 - _whole.center.dx * scale,
          _Stage._fullTop - _whole.top * scale,
        )
      : Offset(
          size.width * (size.width > size.height * 1.5 ? 0.6 : 0.5) -
              _bust.center.dx * scale,
          _Stage._halfTop(size) - _bust.top * scale,
        );

  @override
  double get left => origin.dx + 225 * scale;

  @override
  Offset get face => origin + const Offset(362, 240) * scale;

  @override
  VesperZone? zoneAt(Offset local) {
    final at = (local - origin) / scale;
    if (at.dx < 225 || at.dx > 500 || at.dy < 60 || at.dy > 1250) return null;
    if ((at - const Offset(455, 614)).distance < 58) return VesperZone.tape;
    if (at.dy < 165 && at.dx < 375) return VesperZone.hat;
    if (at.dy < 200) return VesperZone.hair;
    if (at.dy < 305) {
      return at.dx > 305 && at.dx < 420 ? VesperZone.face : VesperZone.hair;
    }
    if (at.dy < 485) return VesperZone.coat;
    if (at.dy > 1090) return VesperZone.shoes;
    // Từ bụng xuống chân, chỉ tính khi chạm trúng người.
    return at.dx > 265 && at.dx < 470 ? VesperZone.shorts : null;
  }
}

/// Vị trí nhân vật trong khung, dùng chung cho phần vẽ và phần nhận chạm.
class _Stage {
  _Stage.at(this.size, this.full, this.scale);

  _Stage(this.size, this.full)
    : scale = full
          ? math.min(
              size.width / _fullView.width,
              (size.height - _fullTop) / _fullView.height,
            )
          // Luôn thấy đủ bề ngang gương mặt, khung thấp thì cắt bớt phần dưới.
          : math.max(
              math.min(
                size.width / _view.width,
                (size.height - _halfTop(size)) / _halfSeen(size),
              ),
              // Khung cao và hẹp thì phóng to, để ảnh vẫn chạm đáy khung.
              (size.height - _halfTop(size)) / 1850,
            );

  /// Vùng nhìn thấy trong ảnh gốc: đủ mũ, tới thân trên.
  static const _view = Rect.fromLTRB(80, 90, 1560, 1700);

  /// 0 khi khung thu nhỏ lúc gõ phím, 1 khi đủ cao để thấy cả thân trên.
  static double _room(Size size) => ((size.height - 96) / 64).clamp(0.0, 1.0);
  static double _halfTop(Size size) => _fullTop * _room(size);

  /// Bề cao ảnh gốc lọt trong khung. Khung quá thấp thì chỉ lấy gương mặt.
  static double _halfSeen(Size size) =>
      1180 + (_view.height - 1180) * _room(size);

  /// Ảnh cả người có hệ toạ độ riêng; đầu dùng chung với bản nửa người.
  static const _fullView = Rect.fromLTRB(300, 130, 1220, 2650);

  /// Chừa hàng nút ở trên để không che mũ.
  static const _fullTop = 42.0;
  static const neck = Offset(900, 1330);
  static const fullNeck = Offset(761, 646.7);
  static const headScale = 0.3886;
  static const upright = 16.1 * math.pi / 180;
  static const waveLife = 1.3;

  final Size size;
  final bool full;
  final double scale;

  /// Điểm trong khung ứng với gốc toạ độ của ảnh.
  Offset get origin => full
      // Đứng lệch phải để không đè lên tên ở góc trái.
      ? Offset(
          size.width * 0.62 - _fullView.center.dx * scale,
          _fullTop - _fullView.top * scale,
        )
      // Khung nằm ngang cũng đứng lệch phải.
      : Offset(
          size.width * (size.width > size.height * 1.5 ? 0.6 : 0.5) -
              _view.center.dx * scale,
          _halfTop(size) - _view.top * scale,
        );

  /// Mép trái của nhân vật khi đứng cả người.
  double get left => origin.dx + 330 * scale;

  Offset get face =>
      origin + (full ? const Offset(745, 500) : const Offset(800, 960)) * scale;

  /// Chạm trúng phần nào, null khi chạm ra ngoài.
  VesperZone? zoneAt(Offset local) {
    final at = (local - origin) / scale;
    bool within(Offset center, double rx, double ry, [Offset? p]) {
      final d = (p ?? at) - center;
      return math.pow(d.dx / rx, 2) + math.pow(d.dy / ry, 2) < 1;
    }

    if (!full) {
      if (at.dx < 90 || at.dx > 1700 || at.dy < 220) return null;
      if (at.dy < 1150 && !within(const Offset(760, 760), 620, 620)) {
        return null;
      }
      return _headZone(at) ??
          (within(const Offset(1440, 1760), 150, 160)
              ? VesperZone.tape
              : VesperZone.coat);
    }
    if (at.dx < 330 || at.dx > 1180 || at.dy < 130 || at.dy > 2620) return null;
    if (at.dy < 620) {
      if ((at.dx - 740).abs() > 240) return null;
      final d = at - fullNeck;
      final c = math.cos(-upright);
      final s = math.sin(-upright);
      final inHead =
          neck + Offset(d.dx * c - d.dy * s, d.dx * s + d.dy * c) / headScale;
      return _headZone(inHead) ?? VesperZone.face;
    }
    if (within(const Offset(581, 985), 75, 100) ||
        within(const Offset(924, 930), 75, 100)) {
      return VesperZone.tape;
    }
    if (at.dy > 2150) return VesperZone.shoes;
    if (at.dy > 1590) return null;
    return at.dy > 1180 && at.dx > 465 && at.dx < 1010
        ? VesperZone.shorts
        : VesperZone.coat;
  }

  static VesperZone? _headZone(Offset p) {
    bool within(Offset c, double rx, double ry) =>
        math.pow((p.dx - c.dx) / rx, 2) + math.pow((p.dy - c.dy) / ry, 2) < 1;
    if (within(const Offset(430, 450), 270, 260)) return VesperZone.hat;
    if (within(const Offset(800, 990), 330, 270)) return VesperZone.face;
    return p.dy < 1230 ? VesperZone.hair : null;
  }
}

class _VesperPainter extends CustomPainter {
  _VesperPainter(
    this.art,
    this.casual,
    this.rig,
    this.waves,
    Listenable repaint, {
    required this.fullBody,
    required this.wordmark,
    this.crop,
  }) : super(repaint: repaint);

  final _VesperArt? art;
  final VesperCasual? casual;
  final VesperRig rig;
  final List<(Offset, double)> waves;
  final bool fullBody;
  final bool wordmark;
  final toy.VesperCrop? crop;

  static const _coral = Color(0xFFFF4163);
  static const _imageSize = Size(1728, 2000);
  static const _poseSize = Size(2008, 2304);

  /// Chỗ đặt ảnh suy nghĩ, để gương mặt trùng cỡ và trùng chỗ với [_bust].
  static const _thinkAt = Offset(-213, -135);
  static const _thinkSize = Size(994, 1214);
  static const _thinkEyes = [Offset(357, 462), Offset(532, 462)];
  static const _thinkEye = Size(122, 90);
  static const _fullSize = Size(1512, 2688);
  static const _shoulders = [Offset(540, 760), Offset(1010, 760)];
  static const _feet = 2560.0;
  static const _ink = Color(0xFF0B0B0B);
  static final _paint = Paint()..filterQuality = FilterQuality.medium;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    if (crop == null) _halftone(canvas, size);
    if (wordmark) _wordmark(canvas, size);
    if (casual case final casual?) {
      final stage = crop == null
          ? _CasualStage(size, fullBody)
          : _CutoutStage(size, crop!, casual: true);
      final at = stage.origin;
      canvas
        ..translate(at.dx, at.dy + rig.rise * size.height)
        ..scale(stage.scale);
      if (fullBody) {
        canvas.drawOval(
          Rect.fromCenter(
            center: const Offset(368, 1240),
            width: 250,
            height: 26,
          ),
          Paint()..color = const Color(0x40000000),
        );
      }
      // Bản nửa người và khuôn mặt không để lộ mẩu tay ở mép.
      if (stage is _CutoutStage && !fullBody) canvas.clipRect(stage.view);
      casual.paint(canvas);
    } else if (art case final art?) {
      final stage = crop == null
          ? _Stage(size, fullBody)
          : _CutoutStage(size, crop!, casual: false);
      final at = stage.origin;
      canvas
        ..translate(at.dx, at.dy + rig.rise * size.height)
        ..scale(stage.scale);
      fullBody ? _full(canvas, art) : _half(canvas, art);
    }
    canvas.restore();
  }

  static double _ramp(double from, double to, double x) {
    final p = ((x - from) / (to - from)).clamp(0.0, 1.0);
    return p * p * (3 - 2 * p);
  }

  /// Chấm in báo của nền, trôi chậm và nhún theo nhạc; chỗ vừa chạm lan ra một
  /// vòng sóng.
  void _halftone(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = _coral);
    // Khung hẹp thì chấm nhỏ lại, để vẫn thấy hoa văn.
    final step = size.shortestSide < 300 ? 8.0 : 9.5;
    final t = rig.still ? 0.0 : rig.t;
    // Gom chấm theo cỡ để vẽ một lượt, nhẹ hơn vẽ từng chấm.
    final sizes = List.generate(14, (_) => <Offset>[]);
    for (var row = 0; row * step < size.height + step; row++) {
      for (var col = 0; col * step * 2 < size.width + step; col++) {
        final at = Offset(col * step * 2 + (row.isOdd ? step : 0), row * step);
        final x = at.dx / size.width;
        final y = at.dy / size.height;
        var v =
            _ramp(0.75, -0.15, (y + 1 - x) * 0.55) +
            _ramp(0.6, 1.25, (y + 1 - x) * 0.7) * 0.9;
        v += 0.07 * math.sin(x * 7 + t * 0.7 + math.sin(y * 5 - t * 0.5));
        v += rig.pulse * 0.16 * v;
        for (final (from, start) in waves) {
          final age = rig.t - start;
          final d = (at - from).distance - age * size.longestSide * 0.75;
          v += math.exp(-d * d / 1500) * (1 - age / _Stage.waveLife) * 0.8;
        }
        if (v < 0.06) continue;
        sizes[(v * 11).round().clamp(1, sizes.length - 1)].add(at);
      }
    }
    final dot = Paint()
      ..color = const Color(0xFFD11C40)
      ..strokeCap = StrokeCap.round;
    for (final (i, points) in sizes.indexed) {
      if (points.isEmpty) continue;
      dot.strokeWidth = i / 11 * 1.58 * step;
      canvas.drawPoints(ui.PointMode.points, points, dot);
    }
  }

  /// Chữ VESPER lớn nằm sau lưng nhân vật.
  void _wordmark(Canvas canvas, Size size) {
    final text = TextPainter(
      text: const TextSpan(
        text: 'VESPER',
        style: TextStyle(
          fontFamily: kSpyDisplayFont,
          fontSize: 100,
          height: 1,
          fontWeight: FontWeight.w800,
          color: Colors.white,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final scale = math.min(
      (size.width - 28) / text.width,
      size.height * 0.5 / text.height,
    );
    // Chữ trượt vào từ trái, ngược hướng với nhân vật bật lên.
    canvas
      ..save()
      ..translate(
        (size.width - text.width * scale) / 2 - rig.rise * size.width * 0.5,
        fullBody ? 54 : math.min(48, size.height * 0.16),
      )
      ..scale(scale);
    text.paint(canvas, Offset.zero);
    canvas.restore();
    text.dispose();
  }

  void _layer(
    Canvas canvas,
    ui.Image image, [
    Size size = _imageSize,
    Paint? paint,
  ]) => canvas.drawImageRect(
    image,
    Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
    Offset.zero & size,
    paint ?? _paint,
  );

  void _half(Canvas canvas, _VesperArt art) {
    // Thân nghiêng và nhún từ hông.
    canvas
      ..translate(900, 2000)
      ..rotate(rig.lean * 0.6 * math.pi / 180)
      ..scale(1 + rig.squash * 0.35, 1 - rig.squash * 0.7)
      ..translate(-900, -2000);
    final posing = rig.posing;
    final pondering = rig.pondering;
    if (posing < 1 && pondering < 1) {
      // Hai dáng khác viền nhau, nên dáng thường cũng mờ dần ở nửa sau.
      pondering > 0.5
          ? canvas.saveLayer(null, _fade(2 - pondering * 2))
          : canvas.save();
      _bust(canvas, art, 1 - math.max(posing, pondering));
      canvas.restore();
    }
    if (pondering > 0) _thinking(canvas, art, pondering);
    if (posing > 0) {
      _layer(canvas, art.pose, _poseSize, _fade(posing));
    }
  }

  static Paint _fade(double opacity) => Paint()
    ..filterQuality = FilterQuality.medium
    ..color = Color.fromRGBO(0, 0, 0, opacity);

  void _thinking(Canvas canvas, _VesperArt art, double opacity) {
    final paint = _fade(opacity);
    canvas
      ..save()
      ..translate(_thinkAt.dx, _thinkAt.dy)
      // Ảnh lưu bằng nửa cỡ gốc.
      ..scale(2)
      ..drawImageRect(
        art.thinking,
        Offset.zero & _thinkSize,
        Offset.zero & _thinkSize,
        paint,
      );
    final row = switch (rig.lid) {
      >= 4 => 2,
      >= 2 => 1,
      _ => rig.glancing ? 0 : null,
    };
    if (row != null) {
      // Các ô cách nhau một khoảng, để viền ô bên cạnh không lem sang.
      for (final (i, at) in _thinkEyes.indexed) {
        canvas.drawImageRect(
          art.thinking,
          Offset(8 + i * 138, 1226 + row * 98) & _thinkEye,
          at & _thinkEye,
          paint,
        );
      }
    }
    canvas.restore();
  }

  /// Thân và đầu dáng thường. [loose] về 0 thì đầu đứng thẳng lại, trùng khít
  /// với ảnh tạo dáng.
  void _bust(Canvas canvas, _VesperArt art, double loose) {
    _layer(canvas, art.body);
    canvas
      ..translate(
        _Stage.neck.dx + rig.shift.dx * 0.45 * loose,
        _Stage.neck.dy + rig.shift.dy * 0.6 * loose,
      )
      ..rotate(rig.nod * loose * math.pi / 180)
      ..translate(-_Stage.neck.dx, -_Stage.neck.dy);
    _head(canvas, art, 1.15);
  }

  void _full(Canvas canvas, _VesperArt art) {
    final hop = rig.hop;
    final shift = rig.shift;
    // Nghiêng từ bàn chân lên, nên giày đứng yên và đùi giữ đúng bề ngang.
    final lean = (rig.lean * 9 + shift.dx * 0.5 + rig.step * 14) / 1900;
    canvas
      ..drawOval(
        Rect.fromCenter(
          center: const Offset(760, _feet + 20),
          width: 860 - hop * 160,
          height: 90,
        ),
        Paint()..color = const Color(0x40000000),
      )
      ..translate(0, _feet - hop * 90)
      ..skew(-lean, 0)
      ..scale(1, 1 - rig.squash * 0.35)
      ..translate(0, -_feet);
    for (final (i, shoulder) in _shoulders.indexed) {
      canvas
        ..save()
        ..clipRect(
          i == 0
              ? const Rect.fromLTRB(-200, 0, 760, 2688)
              : const Rect.fromLTRB(760, 0, 1712, 2688),
        )
        ..translate(shoulder.dx, shoulder.dy)
        ..rotate(
          rig.step * 0.024 + rig.lean * 0.003 + (i == 0 ? hop : -hop) * 0.05,
        )
        ..translate(-shoulder.dx, -shoulder.dy);
      _layer(canvas, art.arms, _fullSize);
      canvas.restore();
    }
    _layer(canvas, art.torso, _fullSize);
    canvas
      ..translate(
        _Stage.fullNeck.dx + shift.dx * 0.3,
        _Stage.fullNeck.dy + shift.dy * 0.3,
      )
      ..rotate(_Stage.upright + rig.nod * math.pi / 180)
      ..scale(_Stage.headScale)
      ..translate(-_Stage.neck.dx, -_Stage.neck.dy);
    _head(canvas, art, 2.9);
  }

  void _head(Canvas canvas, _VesperArt art, double markScale) {
    _layer(canvas, art.head);
    if (rig.blush > 0.02) {
      _cheek(canvas, const Offset(700, 1118), 52);
      _cheek(canvas, const Offset(955, 1040), 38);
    }
    _eye(canvas, art, 0, const Rect.fromLTWH(480, 876, 232, 160));
    _eye(canvas, art, 1, const Rect.fromLTWH(838, 740, 208, 184));
    _cell(
      canvas,
      art,
      rig.mouth,
      352,
      const Rect.fromLTWH(728, 1064, 220, 140),
    );
    _mark(canvas, markScale);
  }

  void _cheek(Canvas canvas, Offset at, double width) {
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(-0.295)
      ..drawOval(
        Rect.fromCenter(center: Offset.zero, width: width * 2, height: 40),
        Paint()
          ..blendMode = BlendMode.multiply
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9)
          ..color = Color.lerp(
            const Color(0xFFFFFFFF),
            const Color(0xFFFF9499),
            rig.blush,
          )!,
      )
      ..restore();
  }

  void _cell(Canvas canvas, _VesperArt art, int column, double row, Rect at) {
    // Ảnh ghép nhỏ bằng nửa bản gốc, mỗi ô chừa hai điểm ở mép.
    canvas.drawImageRect(
      art.atlas,
      Rect.fromLTWH(
        (column * 236 + 2) / 2,
        (row + 2) / 2,
        at.width / 2,
        at.height / 2,
      ),
      at,
      _paint,
    );
  }

  void _eye(Canvas canvas, _VesperArt art, int eye, Rect at) {
    final row = eye * 164.0;
    // Ô 0 là lòng mắt, ô 1 tới 7 là mí khép dần, ô 8 là mắt cười.
    final lid = rig.arcEyes || (rig.winking && eye == 1) ? 8 : 1 + rig.lid;
    if (lid < 7) {
      // Lòng mắt chỉ trượt trong khe mắt, không tràn ra da.
      canvas.saveLayer(at, Paint());
      _cell(canvas, art, 0, row, at);
      canvas.saveLayer(at, Paint()..blendMode = BlendMode.srcATop);
      _cell(canvas, art, 0, row, at.shift(rig.eyes));
      canvas
        ..restore()
        ..restore();
    }
    _cell(canvas, art, lid, row, at);
  }

  /// Dấu cảm xúc vẽ tay cạnh đầu: giật mình, nốt nhạc, lấp lánh, giọt mồ hôi,
  /// chữ z khi ngủ và gân giận.
  void _mark(Canvas canvas, double scale) {
    final path = _marks[rig.mood];
    if (path == null) return;
    final asleep = rig.asleep;
    final fade = asleep ? 1.0 : ((1.5 - rig.since) * 5).clamp(0.0, 1.0);
    if (fade == 0) return;
    final pop = rig.still ? 1.0 : math.min(1.0, rig.since / 0.18);
    final float = asleep && !rig.still ? math.sin(rig.t * 1.4) * 14 : 0.0;
    canvas
      ..save()
      ..translate(1230, 420 - float)
      ..scale(scale * (pop < 1 ? pop * 1.25 : 1));
    for (final (color, width) in [(Colors.white, 34.0), (_ink, 16.0)]) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = width
          ..color = color.withValues(alpha: fade),
      );
    }
    canvas.restore();
  }

  static Path _lines(List<List<double>> strokes, {bool close = false}) {
    final path = Path();
    for (final s in strokes) {
      path.moveTo(s[0], s[1]);
      for (var i = 2; i < s.length; i += 2) {
        path.lineTo(s[i], s[i + 1]);
      }
      if (close) path.close();
    }
    return path;
  }

  static final Map<VesperMood, Path> _marks = {
    VesperMood.surprised: _lines([
      [0, 0, -34, -74],
      [46, 12, 62, -70],
      [88, 50, 158, 6],
    ]),
    VesperMood.happy:
        _lines([
            [10, 40, 10, -60, 74, -78, 74, 18],
          ])
          ..addOval(Rect.fromCircle(center: const Offset(-8, 44), radius: 18))
          ..addOval(Rect.fromCircle(center: const Offset(56, 22), radius: 18)),
    VesperMood.wink: _lines([
      [30, -70, 42, -30, 82, -20, 42, -8, 30, 32, 18, -8, -22, -20, 18, -30],
    ], close: true),
    VesperMood.shy: Path()
      ..moveTo(30, -60)
      ..cubicTo(70, 0, 60, 40, 30, 40)
      ..cubicTo(0, 40, -10, 0, 30, -60)
      ..close(),
    VesperMood.sleepy: _lines([
      [-10, 0, 46, 0, -10, 60, 46, 60],
      [70, -80, 140, -80, 70, -4, 140, -4],
    ]),
    VesperMood.annoyed: Path()
      ..moveTo(0, -50)
      ..cubicTo(4, -10, -10, 4, -50, 0)
      ..moveTo(40, -50)
      ..cubicTo(36, -10, 50, 4, 90, 0)
      ..moveTo(0, 80)
      ..cubicTo(4, 40, -10, 26, -50, 30)
      ..moveTo(40, 80)
      ..cubicTo(36, 40, 50, 26, 90, 30),
  };

  @override
  bool shouldRepaint(_VesperPainter old) =>
      old.art != art ||
      old.casual != casual ||
      old.fullBody != fullBody ||
      old.wordmark != wordmark ||
      old.crop != crop;
}
