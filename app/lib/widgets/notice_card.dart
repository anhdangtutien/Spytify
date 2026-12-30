import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Thẻ báo nhỏ ở góc trên của app. Đặt trong [Stack] phủ cả cửa sổ.
class NoticeCard extends StatelessWidget {
  const NoticeCard({
    super.key,
    required this.id,
    required this.palette,
    required this.title,
    required this.body,
    required this.actions,
    this.label,
    this.art,
    this.titleSize = 24,
    this.fillFirstAction = false,
  });

  /// Đổi mã thì thẻ trượt vào lại như một thẻ mới.
  final Object id;
  final SpyPalette palette;
  final String title;
  final String body;
  final List<Widget> actions;

  /// Dòng chữ nhỏ có màu phía trên tiêu đề.
  final (String, Color)? label;

  /// Tranh sát mép trên của thẻ. Null thì thẻ chỉ có chữ.
  final Widget? art;
  final double titleSize;

  /// Nút đầu chiếm hết chỗ trống, các nút sau nằm cạnh.
  final bool fillFirstAction;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final size = MediaQuery.sizeOf(context);
    final phone = size.width < 700;
    return Positioned(
      top: phone ? MediaQuery.paddingOf(context).top + 12 : 84,
      right: phone ? 12 : 28,
      left: phone ? 12 : null,
      width: phone ? null : 372,
      child: TweenAnimationBuilder<double>(
        key: ValueKey(id),
        tween: Tween(begin: 0, end: 1),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 340),
        curve: Curves.easeOutCubic,
        builder: (context, t, child) => Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * -8),
            child: child,
          ),
        ),
        child: Semantics(
          container: true,
          liveRegion: true,
          child: Material(
            color: art == null ? p.dialogSurface : p.canvas,
            borderRadius: BorderRadius.circular(28),
            clipBehavior: art == null ? Clip.none : Clip.antiAlias,
            elevation: 12,
            child: Container(
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: p.borderStrong),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Tranh nằm ngoài vùng cuộn để luôn sát mép trên của thẻ.
                  if (art != null)
                    SizedBox(
                      height: phone ? 104 : 132,
                      child: ExcludeSemantics(child: art),
                    ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      22,
                      art == null ? 20 : 14,
                      22,
                      20,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Nội dung do Admin gõ có thể dài, cuộn để nút luôn bấm được.
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: size.height * 0.4,
                          ),
                          child: SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (label case (final text, final color))
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: Text(
                                      text,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: color,
                                      ),
                                    ),
                                  ),
                                if (title.isNotEmpty)
                                  Text(
                                    title,
                                    style: spyDisplayStyle(p, size: titleSize),
                                  ),
                                if (title.isNotEmpty && body.isNotEmpty)
                                  const SizedBox(height: 6),
                                if (body.isNotEmpty)
                                  Text(
                                    body,
                                    style: TextStyle(
                                      fontSize: 15,
                                      height: 1.4,
                                      color: p.textSecondary,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (fillFirstAction)
                          Row(
                            children: [
                              for (final (i, action) in actions.indexed) ...[
                                if (i > 0) const SizedBox(width: 10),
                                if (i == 0) Expanded(child: action) else action,
                              ],
                            ],
                          )
                        else
                          Wrap(spacing: 10, runSpacing: 10, children: actions),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
