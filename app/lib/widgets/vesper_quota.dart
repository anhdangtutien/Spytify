import 'dart:async';
import 'dart:math' as math;

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Hạn mức token trong ngày dưới ô nhắn tin: vòng tròn đầy dần theo phần đã
/// dùng, kèm thời gian còn lại tới lúc có hạn mức mới.
class VesperQuota extends StatefulWidget {
  const VesperQuota({
    super.key,
    required this.palette,
    required this.left,
    required this.resetsAt,
    this.compact = false,
    this.centered = true,
    this.padding,
  });

  final SpyPalette palette;

  /// Phần còn lại, từ 0 đến 1.
  final double left;

  /// Lúc có hạn mức mới, null khi máy chủ chưa cho biết.
  final DateTime? resetsAt;

  /// Kiểu gọn đặt trong ô nhắn tin: chỉ hiện vòng tròn và phần trăm.
  final bool compact;

  /// Căn giữa khi đứng riêng, căn trái khi nằm cuối bảng chọn.
  final bool centered;
  final EdgeInsetsGeometry? padding;

  /// Phần trăm đã dùng. 0 chỉ hiện khi chưa dùng gì, 100 chỉ hiện khi đã hết hẳn.
  static int usedPercent(double left) => switch (left) {
    <= 0 => 100,
    >= 1 => 0,
    _ => ((1 - left) * 100).round().clamp(1, 99),
  };

  /// Làm tròn lên phút, để không bao giờ ghi "0 phút" khi vẫn còn phải chờ.
  static String resetText(Duration wait) {
    final minutes = (wait.inMilliseconds / Duration.millisecondsPerMinute)
        .ceil();
    final h = minutes ~/ 60;
    final m = minutes % 60;
    final vi = [if (h > 0) '$h giờ', if (m > 0 || h == 0) '$m phút'];
    final en = [if (h > 0) '$h hr', if (m > 0 || h == 0) '$m min'];
    return tr('Reset sau ${vi.join(' ')}', 'Resets in ${en.join(' ')}');
  }

  @override
  State<VesperQuota> createState() => _VesperQuotaState();
}

class _VesperQuotaState extends State<VesperQuota> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(VesperQuota old) {
    super.didUpdateWidget(old);
    if (old.resetsAt != widget.resetsAt) _schedule();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  /// Vẽ lại đúng lúc số phút đổi.
  void _schedule() {
    _tick?.cancel();
    final resetsAt = widget.resetsAt;
    if (resetsAt == null) return;
    final ms = resetsAt.difference(DateTime.now()).inMilliseconds;
    _tick = Timer(
      Duration(milliseconds: ms % Duration.millisecondsPerMinute + 1),
      () => setState(_schedule),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final now = DateTime.now();
    var left = widget.left;
    var resetsAt = widget.resetsAt;
    // Qua giờ reset mà chưa hỏi lại máy chủ thì đã có hạn mức mới.
    while (resetsAt != null && !resetsAt.isAfter(now)) {
      left = 1;
      resetsAt = resetsAt.add(const Duration(days: 1));
    }
    final used = VesperQuota.usedPercent(left);
    final color = used >= 100
        ? p.danger
        : used >= 80
        ? p.warning
        : p.accent;
    final ring = TweenAnimationBuilder<double>(
      tween: Tween(end: used / 100),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 400),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) => CustomPaint(
        size: const Size.square(18),
        painter: _RingPainter(
          value: value,
          color: color,
          track: p.textPrimary.withValues(alpha: 0.18),
        ),
      ),
    );
    if (widget.compact) {
      final compactRow = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ring,
          const SizedBox(width: 6),
          Text(
            '$used%',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: used >= 80 ? color : p.textSecondary,
            ),
          ),
        ],
      );
      return resetsAt == null
          ? compactRow
          : Tooltip(
              triggerMode: TooltipTriggerMode.tap,
              message: _tip(context, resetsAt),
              child: compactRow,
            );
    }
    final row = Row(
      mainAxisAlignment: widget.centered
          ? MainAxisAlignment.center
          : MainAxisAlignment.start,
      children: [
        ring,
        const SizedBox(width: 8),
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: tr('Đã dùng $used%', '$used% used'),
                  style: TextStyle(
                    color: p.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (resetsAt != null)
                  TextSpan(
                    text:
                        ' · ${VesperQuota.resetText(resetsAt.difference(now))}',
                  ),
              ],
            ),
            style: TextStyle(fontSize: 12, color: p.textSecondary),
          ),
        ),
      ],
    );
    return Padding(
      padding: widget.padding ?? const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: resetsAt == null
          ? row
          : Tooltip(
              triggerMode: TooltipTriggerMode.tap,
              message: _tip(context, resetsAt),
              child: row,
            ),
    );
  }

  /// Giờ reset theo múi giờ của máy đang dùng.
  static String _tip(BuildContext context, DateTime resetsAt) {
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(resetsAt.toLocal()),
      alwaysUse24HourFormat: spyLanguage != 'en',
    );
    return tr(
      'Token AI hôm nay. Có hạn mức mới lúc $time.',
      "Today's AI tokens. New limit at $time.",
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.value,
    required this.color,
    required this.track,
  });

  final double value;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 3.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawOval(rect, paint..color = track);
    if (value <= 0) return;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      value * 2 * math.pi,
      false,
      paint..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.color != color || old.track != track;
}
