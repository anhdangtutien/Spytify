part of '../spyjam_screen.dart';

/// Chữ của một tin nhắn, với các chỗ nhắc tên được tô nổi và icon Vesper hiện
/// trực tiếp trong dòng.
///
/// Tin nhắn riêng thì để trống [serverId], khi đó chữ giữ nguyên (vẫn hiện icon).
List<InlineSpan> _chatSpans(
  BuildContext context,
  FerrumController c,
  String text, {
  String? serverId,
  String? senderId,
  double size = 16,
}) {
  final mentions = serverId == null
      ? const <SpyMention>[]
      : findSpyMentions(
          text,
          c.spyMembers,
          everyone: c.managesServer(serverId, senderId),
        );
  final spans = <InlineSpan>[];
  void addSegment(String segment) {
    if (segment.isEmpty) return;
    final iconSize = (size * 1.75).clamp(24.0, 34.0);
    for (final part in splitVesperIcons(segment)) {
      if (part.icon case final icon?) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Tooltip(
                message: icon.label,
                child: Image.asset(
                  icon.asset,
                  width: iconSize,
                  height: iconSize,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                ),
              ),
            ),
          ),
        );
      } else if (part.text case final plain? when plain.isNotEmpty) {
        spans.add(TextSpan(text: plain));
      }
    }
  }

  var at = 0;
  for (final (:start, :end, :member) in mentions) {
    if (start > at) addSegment(text.substring(at, start));
    spans.add(
      WidgetSpan(
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        child: _MentionChip(controller: c, member: member, size: size),
      ),
    );
    at = end;
  }
  if (at < text.length) addSegment(text.substring(at));
  return spans;
}

/// Tên được nhắc trong tin nhắn, bấm để xem hồ sơ.
class _MentionChip extends StatelessWidget {
  const _MentionChip({
    required this.controller,
    required this.member,
    required this.size,
  });

  final FerrumController controller;

  /// Trống nghĩa là nhắc cả máy chủ.
  final SpyJamMember? member;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final member = this.member;
    final name = member == null
        ? 'everyone'
        : member.displayName.trim().isEmpty
        ? member.username
        : member.displayName.trim();
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        color: p.textPrimary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '@$name',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w700,
          color: p.textPrimary,
        ),
      ),
    );
    if (member == null) return chip;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => showMemberProfileDialog(
          context,
          controller,
          name: name,
          handle: member.username,
          role: _roleName(member.roleLabel),
        ),
        child: chip,
      ),
    );
  }
}

bool _isPasteKey(KeyEvent event) =>
    event is KeyDownEvent &&
    event.logicalKey == LogicalKeyboardKey.keyV &&
    (Platform.isMacOS
        ? HardwareKeyboard.instance.isMetaPressed
        : HardwareKeyboard.instance.isControlPressed);

/// Ảnh đã chọn hoặc dán, chờ bấm gửi.
class _PendingImage extends ValueNotifier<String?> {
  _PendingImage() : super(null);

  bool sending = false;

  /// Vì sao lần gửi vừa rồi không được, hiện ngay cạnh ảnh.
  String? error;
  bool _disposed = false;

  void pick(String path) {
    if (sending) return;
    _deletePasted();
    error = null;
    value = path;
  }

  /// Có chữ trong bộ nhớ tạm thì để ô nhắn dán chữ như thường.
  Future<void> paste(FerrumController c) async {
    try {
      final copied = await Clipboard.getData(Clipboard.kTextPlain);
      if (copied?.text?.trim().isNotEmpty ?? false) return;
    } catch (_) {}
    final path = await c.clipboardImagePath();
    if (path != null && !_disposed) pick(path);
  }

  Future<String?> upload(FerrumController c, {required String scope}) async {
    sending = true;
    error = null;
    notifyListeners();
    try {
      final url = await c.uploadImageToR2(
        folder: 'chat',
        scope: scope,
        filePath: value!,
      );
      if (url == null) error = c.uploadError;
      return url;
    } finally {
      sending = false;
      _disposed ? _deletePasted() : notifyListeners();
    }
  }

  void clear() {
    _deletePasted();
    value = null;
  }

  /// Ảnh chụp dán vào được lưu tạm; tệp của người dùng thì không đụng tới.
  void _deletePasted() {
    final path = value;
    if (path == null) return;
    final name = path.split(RegExp(r'[/\\]')).last;
    if (name.startsWith('spytify_clip_')) File(path).delete().ignore();
  }

  @override
  void dispose() {
    _disposed = true;
    if (!sending) _deletePasted();
    super.dispose();
  }
}

/// Ảnh đang chờ gửi, hiện ngay trên ô nhắn.
class _PendingImageCard extends StatelessWidget {
  const _PendingImageCard({
    required this.image,
    required this.palette,
    this.margin = EdgeInsets.zero,
  });

  final _PendingImage image;
  final SpyPalette palette;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return ListenableBuilder(
      listenable: image,
      builder: (context, _) {
        final path = image.value;
        if (path == null) return const SizedBox.shrink();
        return Container(
          margin: margin,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: p.surfaceElevated,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.file(
                  File(path),
                  width: 96,
                  height: 72,
                  cacheWidth: 288,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => SizedBox(
                    width: 96,
                    height: 72,
                    child: Icon(Icons.image_outlined, color: p.textMuted),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  image.sending
                      ? tr('Đang gửi ảnh...', 'Sending picture...')
                      : image.error ??
                            tr(
                              'Ảnh sẽ gửi cùng tin nhắn',
                              'Picture ready to send',
                            ),
                  style: TextStyle(
                    fontSize: 15,
                    color: image.error == null ? p.textSecondary : p.danger,
                  ),
                ),
              ),
              if (image.sending)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: p.accent,
                    ),
                  ),
                )
              else
                _RoundButton(
                  palette: p,
                  icon: Icons.close_rounded,
                  tooltip: tr('Bỏ ảnh', 'Remove picture'),
                  onTap: image.clear,
                  filled: false,
                ),
            ],
          ),
        );
      },
    );
  }
}
