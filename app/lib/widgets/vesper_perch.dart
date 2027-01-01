import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/vesper_spot.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/vesper_button.dart';

/// Vesper đứng trên thanh phát nhạc ở mọi trang, bấm vào thì mở trò chuyện ngay
/// trên trang đang xem. Khung app đặt một lần, nên đổi trang Vesper vẫn đứng đó.
class VesperPerch extends StatelessWidget {
  const VesperPerch({
    super.key,
    required this.controller,
    this.compact = false,
  });

  final FerrumController controller;
  final bool compact;

  /// Nhường góc cho ô nhắn tin và thanh điều khiển phòng thoại của Spy Jam.
  static bool _hidden(FerrumController c) =>
      c.section == NavSection.spyjam &&
      (c.inListeningRoom ||
          c.spyJamChatInCorner ||
          c.spyJamMobileFullScreenChat);

  /// Ở Sóng thì thẻ nằm trong trang, trang tự lo cả nút tròn khi cuộn xuống.
  static bool _inPage(FerrumController c) =>
      c.vesperSpot == VesperSpot.card && c.section == NavSection.home;

  /// Cho trang thêm khoảng trống ở cuối, để cuộn được hàng cuối ra khỏi Vesper.
  static Widget reserve(
    BuildContext context,
    FerrumController c, {
    bool compact = false,
    required Widget child,
  }) {
    final media = MediaQuery.of(context);
    final room = _hidden(c) || _inPage(c)
        ? 0.0
        : c.vesperSpot == VesperSpot.card
        ? 64.0
        : VesperButton.standSize(c.vesperStyle, compact: compact).height -
              (compact ? 8 : 24);
    return MediaQuery(
      data: media.copyWith(
        padding: media.padding.copyWith(bottom: media.padding.bottom + room),
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      layoutBuilder: (child, leaving) => Stack(
        alignment: Alignment.bottomRight,
        clipBehavior: Clip.none,
        children: [...leaving, ?child],
      ),
      child: _hidden(c) || _inPage(c)
          ? const SizedBox.shrink()
          : c.vesperSpot == VesperSpot.card
          ? Padding(
              key: const ValueKey('round'),
              padding: compact
                  ? const EdgeInsets.fromLTRB(0, 0, 12, 6)
                  : const EdgeInsets.fromLTRB(0, 0, 4, 16),
              child: VesperButton.round(controller: c),
            )
          : VesperButton.stand(
              key: const ValueKey('stand'),
              controller: c,
              compact: compact,
              // Trang khác có chữ và nút sát góc, lời mời chỉ hiện ở Sóng.
              invite: c.section == NavSection.home,
            ),
    );
  }
}
