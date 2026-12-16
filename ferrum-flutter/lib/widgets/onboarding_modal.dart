import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';

Future<void> showOnboardingModal(
  BuildContext context,
  FerrumController controller,
) async {
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.76),
    builder: (_) => _OnboardingDialog(controller: controller),
  );
}

class _OnboardingStep {
  const _OnboardingStep({
    required this.icon,
    required this.tag,
    required this.title,
    required this.description,
    required this.tip,
  });

  final IconData icon;
  final String tag;
  final String title;
  final String description;
  final String tip;
}

const _onboardingSteps = <_OnboardingStep>[
  _OnboardingStep(
    icon: Icons.auto_awesome_rounded,
    tag: 'KHỞI ĐẦU',
    title: 'Chào mừng đến Spytify Ferrum',
    description:
        'Kiến trúc lai giữa giao diện Flutter mượt mà và lõi âm thanh Rust hiệu năng cao, tối ưu RAM/CPU/GPU.',
    tip: 'Bạn có thể mở lại hướng dẫn này bất kỳ lúc nào trong Cài đặt → Hỗ trợ & Liên hệ.',
  ),
  _OnboardingStep(
    icon: Icons.headphones_rounded,
    tag: 'SMART DJ',
    title: 'Trang chủ & Smart DJ',
    description:
        'Khám phá các bản Mix theo tâm trạng (Chill, Focus, Workout, Party) và danh sách gợi ý thông minh.',
    tip: 'Bấm vào bài tiếp theo ở thanh phát nhạc để xem trước Smart DJ đang chuẩn bị gì.',
  ),
  _OnboardingStep(
    icon: Icons.search_rounded,
    tag: 'ĐA NGUỒN',
    title: 'Tìm kiếm đa nguồn',
    description:
        'Tìm kiếm và phát ngay từ YouTube Stream, SoundCloud, Audius Hi-Fi, Spytify Artist hoặc Bộ nhớ máy.',
    tip: 'Chuyển nhanh giữa các tab nguồn ngay bên dưới ô tìm kiếm.',
  ),
  _OnboardingStep(
    icon: Icons.library_music_rounded,
    tag: 'THƯ VIỆN',
    title: 'Thư viện & Album cá nhân',
    description:
        'Quản lý bài hát yêu thích, tạo Album riêng, nhập playlist từ URL ngoài hoặc lưu trực tiếp từ hàng đợi.',
    tip: 'Nhấn "Lưu thành Album" trong Hàng đợi để tạo nhanh bộ sưu tập mới.',
  ),
  _OnboardingStep(
    icon: Icons.album_rounded,
    tag: 'LOSSLESS',
    title: 'Nhạc Lossless & Bộ nhớ máy',
    description:
        'Quét thư mục nhạc FLAC/WAV/MP3 trên máy, hỗ trợ tải nhạc offline với hộp thoại chọn chất lượng.',
    tip: 'Bấm biểu tượng tải xuống trên thanh phát nhạc để chọn FLAC 24-bit, MP3 320k hoặc AAC.',
  ),
  _OnboardingStep(
    icon: Icons.graphic_eq_rounded,
    tag: 'ÂM THANH DSP',
    title: 'Equalizer 10-band & Crossfade DSP',
    description:
        'Tinh chỉnh 10 dải tần (32Hz–16kHz), Bass Boost, âm thanh 3D, Crossfade 0–12s và Hẹn giờ tắt nhạc.',
    tip: 'Biểu tượng EQ trên thanh phát nhạc hiển thị luôn số giây Crossfade đang bật.',
  ),
  _OnboardingStep(
    icon: Icons.lyrics_rounded,
    tag: 'KARAOKE',
    title: 'Karaoke & Lời bài hát đồng bộ',
    description:
        'Tự động tải lời đồng bộ từ LRCLIB, hỗ trợ tách giọng ca sĩ (Vocal Cut) và Chế độ Rạp hát (Theater).',
    tip: 'Nhấn nút toàn màn hình cạnh Volume để bật sân khấu Theater tối giản.',
  ),
  _OnboardingStep(
    icon: Icons.phonelink_rounded,
    tag: 'LAN REMOTE',
    title: 'Spytify Remote qua mạng LAN',
    description:
        'Điều khiển phát/tạm dừng, chuyển bài, âm lượng trực tiếp từ trình duyệt điện thoại trong cùng Wi-Fi.',
    tip: 'Mở modal Remote trên thanh tiêu đề để quét hoặc sao chép địa chỉ LAN + mã PIN.',
  ),
  _OnboardingStep(
    icon: Icons.groups_rounded,
    tag: 'SPY JAM',
    title: 'Phòng nghe chung Spy Jam',
    description:
        'Tham gia máy chủ cộng đồng, trò chuyện trong kênh chat, nghe nhạc đồng bộ với Rythm DJ Bot.',
    tip: 'Cài đặt máy chủ cho phép tùy biến Bot, Tag sở thích và mời bạn qua liên kết.',
  ),
  _OnboardingStep(
    icon: Icons.forum_rounded,
    tag: 'DM & LIVEKIT',
    title: 'Trò chuyện riêng & Phòng thoại LiveKit',
    description:
        'Nhắn tin riêng (DM) với bạn bè và tham gia phòng thoại độ trễ thấp tích hợp sẵn ngay trong Spy Jam.',
    tip: 'Khi vào phòng thoại, thanh điều hướng bên trái sẽ hiển thị huy hiệu LIVE.',
  ),
  _OnboardingStep(
    icon: Icons.palette_rounded,
    tag: 'CÁ NHÂN HÓA',
    title: 'Hồ sơ, Sáng/Tối & Giáng sinh',
    description:
        'Tùy chỉnh ảnh bìa 3:1, ảnh đại diện, chủ đề Sáng/Tối, hiệu ứng tuyết rơi Giáng sinh và màu nhấn riêng.',
    tip: 'Mọi cài đặt giao diện đều đồng bộ ngay lập tức không cần khởi động lại.',
  ),
  _OnboardingStep(
    icon: Icons.celebration_rounded,
    tag: 'HOÀN TẤT',
    title: 'Sẵn sàng thưởng thức âm nhạc!',
    description:
        'Mọi tính năng đã sẵn sàng. Chúc bạn có những giờ phút nghe nhạc tuyệt vời cùng Spytify Ferrum.',
    tip: 'Mẹo nhanh: Phím Space để phát/tạm dừng, Ctrl+F để nhảy nhanh tới ô Tìm kiếm.',
  ),
];

class _OnboardingDialog extends StatefulWidget {
  const _OnboardingDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_OnboardingDialog> createState() => _OnboardingDialogState();
}

class _OnboardingDialogState extends State<_OnboardingDialog> {
  int _stepIndex = 0;

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    final step = _onboardingSteps[_stepIndex];
    final total = _onboardingSteps.length;
    final isLast = _stepIndex == total - 1;

    return Dialog(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: p.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: p.accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: p.accent.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      'Bước ${_stepIndex + 1}/$total · ${step.tag}',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: p.accent,
                      ),
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(
                      'Bỏ qua',
                      style: TextStyle(fontSize: 12, color: p.textMuted),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: List.generate(total, (idx) {
                  final active = idx <= _stepIndex;
                  return Expanded(
                    child: Container(
                      height: 4,
                      margin: EdgeInsets.only(right: idx == total - 1 ? 0 : 4),
                      decoration: BoxDecoration(
                        color: active ? p.accent : p.surfaceElevated,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: p.surfaceElevated.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: p.accent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: p.accent.withValues(alpha: 0.4),
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Icon(step.icon, size: 22, color: p.accent),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      step.title,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      step.description,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.5,
                        color: p.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.lightbulb_outline_rounded,
                            size: 15,
                            color: p.accent,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              step.tip,
                              style: TextStyle(
                                fontSize: 11,
                                color: p.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  OutlinedButton(
                    onPressed: _stepIndex > 0
                        ? () => setState(() => _stepIndex--)
                        : null,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.textSecondary,
                      side: BorderSide(color: p.border),
                    ),
                    child: const Text('Quay lại'),
                  ),
                  const Spacer(),
                  FilledButton.icon(
                    onPressed: () {
                      if (isLast) {
                        Navigator.of(context).pop();
                      } else {
                        setState(() => _stepIndex++);
                      }
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: p.accent,
                      foregroundColor: p.onAccent,
                    ),
                    icon: Icon(
                      isLast
                          ? Icons.check_rounded
                          : Icons.arrow_forward_rounded,
                      size: 15,
                    ),
                    label: Text(isLast ? 'Bắt đầu ngay' : 'Tiếp theo'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
