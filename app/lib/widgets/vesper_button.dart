import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/vesper_outfit.dart';
import 'package:spytify_ferrum/state/vesper_spot.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/vesper_chibi.dart';
import 'package:spytify_ferrum/widgets/vesper_figure.dart';
import 'package:spytify_ferrum/widgets/vesper_panel.dart';

enum _Shape { stand, card, round }

/// Nút mở trò chuyện với Vesper-07. Vesper làm theo việc đang diễn ra:
/// lắc theo nhạc, ôm băng khi tải, ngủ khi hết lượt hỏi.
class VesperButton extends StatefulWidget {
  /// Đứng cả người ở góc màn hình. Người mới thấy lời mời "Hỏi Vesper", bấm một
  /// lần rồi thì chỉ hiện khi rê chuột.
  const VesperButton.stand({
    super.key,
    required this.controller,
    this.compact = false,
    this.invite = true,
  }) : _shape = _Shape.stand;

  /// Thẻ nằm trong trang, có câu cho biết Vesper đang làm gì.
  const VesperButton.card({super.key, required this.controller})
    : compact = false,
      invite = false,
      _shape = _Shape.card;

  /// Chỉ gương mặt, thay cho thẻ khi trang đã cuộn xuống.
  const VesperButton.round({super.key, required this.controller})
    : compact = false,
      invite = false,
      _shape = _Shape.round;

  /// Cỡ khi đứng trên máy tính, điện thoại nhỏ hơn một chút. Dáng anime cao và
  /// thon nên cần khung cao hơn.
  static Size standSize(VesperStyle style, {bool compact = false}) =>
      style.chibiOnWave
      ? const Size(136, 160) * (compact ? 0.8 : 1)
      : const Size(112, 230) * (compact ? 0.7 : 1);

  final FerrumController controller;
  final bool compact;

  /// Hiện lời mời cho người chưa mở lần nào, không cần rê chuột.
  final bool invite;
  final _Shape _shape;

  @override
  State<VesperButton> createState() => _VesperButtonState();
}

typedef _Seen = ({
  VesperMood mood,
  VesperOutfit outfit,
  VesperStyle style,
  bool opened,
  bool visible,
});

class _VesperButtonState extends State<VesperButton> {
  bool _hovered = false;
  bool _focused = false;
  int _taps = 0;
  late _Seen _seen = _look();

  _Seen _look() {
    final c = widget.controller;
    final chat = c.vesper;
    final reset = chat.tokensResetAt;
    final spent =
        chat.tokensLeft == 0 &&
        (reset == null || reset.isAfter(DateTime.now()));
    final download = c.downloads.shown;
    final mood = chat.replying
        ? VesperMood.thinking
        : c.snapshot.isLoading || (download != null && !download.finished)
        ? VesperMood.loading
        : spent
        ? VesperMood.sleep
        : chat.error != null
        ? VesperMood.confused
        : c.snapshot.hasTrack && c.snapshot.isPlaying
        ? VesperMood.music
        : VesperMood.idle;
    return (
      mood: mood,
      outfit: c.vesperOutfit,
      style: c.vesperStyle,
      opened: chat.opened,
      visible: c.isAppVisible,
    );
  }

  List<Listenable> _sources(FerrumController c) => [c, c.vesper, c.downloads];

  @override
  void initState() {
    super.initState();
    for (final s in _sources(widget.controller)) {
      s.addListener(_refresh);
    }
  }

  @override
  void didUpdateWidget(VesperButton old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      for (final s in _sources(old.controller)) {
        s.removeListener(_refresh);
      }
      for (final s in _sources(widget.controller)) {
        s.addListener(_refresh);
      }
    }
    _seen = _look();
  }

  @override
  void dispose() {
    for (final s in _sources(widget.controller)) {
      s.removeListener(_refresh);
    }
    super.dispose();
  }

  /// Bộ điều khiển báo liên tục khi phát nhạc, chỉ dựng lại khi có gì đổi.
  void _refresh() {
    final now = _look();
    if (now != _seen) setState(() => _seen = now);
  }

  void _open() {
    setState(() => _taps++);
    widget.controller.vesper.markOpened();
    unawaited(showVesperPanel(context, widget.controller));
  }

  static String get _name => tr('Hỏi Vesper', 'Ask Vesper');

  String get _status =>
      _seen.outfit == VesperOutfit.casual ? _casualStatus : _spyStatus;

  /// Bộ casual nói giọng nũng nịu.
  String get _casualStatus => switch (_seen.mood) {
    VesperMood.music => tr('Bài này hay ghê á', 'I love this one'),
    VesperMood.loading => tr('Đợi mình xíu nha', 'Wait for me a bit'),
    VesperMood.thinking => tr('Ưm, để mình nghĩ', 'Hmm, let me think'),
    VesperMood.confused => tr('Ơ, mình hổng hiểu', "Eh, I don't get it"),
    VesperMood.sleep => tr('Mình ngủ xíu nha', "I'll nap a little"),
    _ => tr('Mở nhạc cho mình đi', 'Play me a song?'),
  };

  String get _spyStatus => switch (_seen.mood) {
    VesperMood.music => tr('Đang nghe cùng bạn', 'Listening with you'),
    VesperMood.loading => tr('Đang tải nhạc', 'Loading music'),
    VesperMood.thinking => tr('Để mình nghĩ chút', 'Let me think'),
    VesperMood.confused => tr(
      'Mình chưa trả lời được',
      "I couldn't answer that",
    ),
    VesperMood.sleep => tr('Mai mình nói tiếp nhé', "Let's talk tomorrow"),
    _ => tr('Hôm nay nghe gì?', 'What are we playing?'),
  };

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: _name,
    value: widget._shape == _Shape.card ? _status : null,
    excludeSemantics: true,
    onTap: _open,
    child: switch (widget._shape) {
      _Shape.stand => _stand(),
      _Shape.card => _card(),
      _Shape.round => Tooltip(message: _name, child: _round()),
    },
  );

  Widget _vesper(VesperCrop crop, Size size) {
    final mood = _seen.mood;
    final greeting = _hovered || _focused;
    final still =
        !_seen.visible ||
        widget.controller.profile.lowPowerEffects ||
        MediaQuery.disableAnimationsOf(context);
    if (_seen.style.chibiOnWave) {
      return VesperChibi(
        mood: mood,
        outfit: _seen.outfit,
        crop: crop,
        size: size,
        greeting: greeting,
        taps: _taps,
        still: still,
      );
    }
    return SizedBox.fromSize(
      size: size,
      child: VesperFigure.cutout(
        crop: crop,
        outfit: _seen.outfit,
        // Bản anime chưa có dáng ôm băng, nên lúc tải cũng là dáng nghĩ.
        thinking: mood == VesperMood.thinking || mood == VesperMood.loading,
        dancing: mood == VesperMood.music,
        sleeping: mood == VesperMood.sleep,
        lost: mood == VesperMood.confused,
        greeting: greeting,
        poses: _taps,
        still: still,
      ),
    );
  }

  Widget _ink({
    required Widget child,
    BorderRadius? radius,
    bool bare = false,
  }) => Material(
    type: MaterialType.transparency,
    child: InkWell(
      onTap: _open,
      onHover: (on) => setState(() => _hovered = on),
      onFocusChange: (on) => setState(() => _focused = on),
      borderRadius: radius,
      hoverColor: bare ? Colors.transparent : null,
      highlightColor: bare ? Colors.transparent : null,
      splashColor: bare ? Colors.transparent : null,
      child: child,
    ),
  );

  Widget _stand() {
    final size = VesperButton.standSize(_seen.style, compact: widget.compact);
    final invite = (widget.invite && !_seen.opened) || _hovered || _focused;
    return SizedBox.fromSize(
      size: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          IgnorePointer(child: _vesper(VesperCrop.full, size)),
          // Chỉ thân người nhận bấm, phần trong suốt hai bên nhường cho trang.
          Positioned(
            left: size.width * 0.22,
            right: size.width * 0.22,
            top: size.height * 0.1,
            bottom: 0,
            child: _ink(
              bare: true,
              radius: BorderRadius.circular(24),
              child: const SizedBox.expand(),
            ),
          ),
          Positioned(
            right: size.width * 0.78,
            top: size.height * 0.08,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: invite ? 1 : 0,
                duration: const Duration(milliseconds: 180),
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(16),
                      topRight: Radius.circular(16),
                      bottomLeft: Radius.circular(16),
                      bottomRight: Radius.circular(3),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Color(0x40000000),
                        blurRadius: 12,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 7,
                    ),
                    child: Text(
                      _name,
                      maxLines: 1,
                      softWrap: false,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0A0A0A),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card() {
    final c = widget.controller;
    final p = c.palette;
    return SpyGlass(
      palette: p,
      blurEnabled: !c.profile.lowPowerEffects,
      radius: 24,
      rim: 4,
      child: _ink(
        child: Row(
          children: [
            ColoredBox(
              color: p.accent,
              child: _vesper(VesperCrop.half, const Size(134, 132)),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _status,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.35,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _round() {
    final c = widget.controller;
    return SpyGlass(
      palette: c.palette,
      blurEnabled: !c.profile.lowPowerEffects,
      radius: 28,
      rim: 4,
      child: _ink(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: c.palette.accent,
            shape: BoxShape.circle,
          ),
          child: ClipOval(
            child: _vesper(VesperCrop.face, const Size.square(48)),
          ),
        ),
      ),
    );
  }
}
