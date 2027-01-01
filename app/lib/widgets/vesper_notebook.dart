import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/state/vesper_chat.dart';
import 'package:spytify_ferrum/state/vesper_memory.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';

/// Mở sổ nhớ: xem, sửa, xóa những gì Vesper biết và các lựa chọn chia sẻ.
Future<void> showVesperNotebook(
  BuildContext context,
  SpyPalette palette,
  VesperChat chat,
) => showDialog<void>(
  context: context,
  builder: (_) => _VesperNotebook(palette: palette, chat: chat),
);

class _VesperNotebook extends StatefulWidget {
  const _VesperNotebook({required this.palette, required this.chat});

  final SpyPalette palette;
  final VesperChat chat;

  @override
  State<_VesperNotebook> createState() => _VesperNotebookState();
}

class _VesperNotebookState extends State<_VesperNotebook> {
  late final _name = TextEditingController(text: _memory.name);
  final _like = TextEditingController();
  final _dislike = TextEditingController();

  /// Mục đang sửa, chữ của nó nằm trong ô nhập bên dưới.
  ({String item, bool liked})? _editing;
  bool _deleting = false;
  bool _deleteFailed = false;

  VesperMemory get _memory => widget.chat.memory;

  @override
  void dispose() {
    _name.dispose();
    _like.dispose();
    _dislike.dispose();
    super.dispose();
  }

  void _add(TextEditingController input, {required bool liked}) {
    final editing = _editing;
    if (editing != null && editing.liked == liked) {
      _memory.rename(editing.item, input.text, liked: liked);
      setState(() => _editing = null);
    } else {
      _memory.add(input.text, liked: liked);
    }
    input.clear();
  }

  void _edit(String item, TextEditingController input, {required bool liked}) {
    setState(() => _editing = (item: item, liked: liked));
    (liked ? _dislike : _like).clear();
    input.text = item;
  }

  void _remove(String item) {
    _memory.remove(item);
    if (_editing?.item != item) return;
    (_editing!.liked ? _like : _dislike).clear();
    setState(() => _editing = null);
  }

  Future<void> _erase() async {
    final sure = await showSpyConfirm(
      context,
      palette: widget.palette,
      title: tr('Xóa sổ nhớ?', 'Erase the notebook?'),
      message: tr(
        'Vesper sẽ quên tên và sở thích của bạn.',
        'Vesper will forget your name and tastes.',
      ),
      confirmLabel: tr('Xóa', 'Erase'),
    );
    if (!sure || !mounted) return;
    _memory.erase();
    _name.clear();
  }

  Future<void> _deleteShared() async {
    setState(() {
      _deleting = true;
      _deleteFailed = false;
    });
    final done = await widget.chat.forgetShared();
    if (!mounted) return;
    setState(() {
      _deleting = false;
      _deleteFailed = !done;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return ListenableBuilder(
      // Báo cả khi sổ đổi lẫn khi máy chủ cho biết quyền của tài khoản.
      listenable: widget.chat,
      builder: (context, _) {
        final m = _memory;
        final premiumOnly = widget.chat.tasteAllowed == false;
        return SpyDialog(
          palette: p,
          title: tr('Sổ nhớ của Vesper', "Vesper's notebook"),
          subtitle: tr(
            'Sổ nằm trên máy này và được gửi kèm khi bạn nhắn cho Vesper.',
            'It stays on this device and goes along with your messages to Vesper.',
          ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SpyField(
                palette: p,
                controller: _name,
                label: tr('Tên của bạn', 'Your name'),
                hint: tr(
                  'Vesper gọi bạn là gì?',
                  'What should Vesper call you?',
                ),
                maxLength: VesperMemory.maxChars,
                onChanged: (value) => m.name = value,
              ),
              const SizedBox(height: 20),
              _list(p, m.likes, _like, liked: true),
              const SizedBox(height: 20),
              _list(p, m.dislikes, _dislike, liked: false),
              const SizedBox(height: 20),
              _choice(
                p,
                tr('Ghi nhớ khi trò chuyện', 'Remember from chats'),
                tr(
                  'Tắt thì Vesper không ghi thêm và không dùng sổ này.',
                  "When off, Vesper won't add to or use this notebook.",
                ),
                m.remember,
                (on) => m.remember = on,
              ),
              _choice(
                p,
                tr('Xem gu nhạc và album', 'See my taste and albums'),
                premiumOnly
                    ? tr(
                        'Dành cho tài khoản Premium. Vesper vẫn nhớ tên và sở thích của bạn.',
                        'For Premium accounts. Vesper still remembers your name and tastes.',
                      )
                    : tr(
                        'Gửi nghệ sĩ hay nghe và tên album, trừ bài trong máy và bài SoundCloud.',
                        'Sends your top artists and album names, except songs on your device and SoundCloud songs.',
                      ),
                m.taste ?? false,
                // Hết Premium vẫn tắt được lựa chọn cũ, chỉ không bật lên được.
                premiumOnly && m.taste != true ? null : (on) => m.taste = on,
              ),
              _choice(
                p,
                tr('Chia sẻ khi bấm 👍 👎', 'Share when I tap 👍 👎'),
                tr(
                  'Gửi vài tin quanh câu đó để cải thiện Vesper, không kèm tài khoản.',
                  'Sends the few messages around that reply to improve Vesper, without your account.',
                ),
                m.share ?? false,
                (on) => m.share = on,
              ),
              if (_deleteFailed)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    tr(
                      'Chưa xóa được. Kiểm tra mạng rồi thử lại nhé.',
                      "Couldn't delete them. Check your connection and try again.",
                    ),
                    style: TextStyle(fontSize: 14, color: p.textPrimary),
                  ),
                ),
            ],
          ),
          actions: [
            if (m.shared.isNotEmpty)
              SpyPillButton(
                palette: p,
                label: tr(
                  'Xóa ${m.shared.length} đoạn đã chia sẻ',
                  'Delete ${m.shared.length} shared chats',
                ),
                height: 44,
                busy: _deleting,
                onTap: _deleteShared,
              ),
            SpyPillButton(
              palette: p,
              label: tr('Xóa sổ nhớ', 'Erase notebook'),
              height: 44,
              onTap: m.isEmpty ? null : _erase,
            ),
          ],
        );
      },
    );
  }

  Widget _list(
    SpyPalette p,
    List<String> items,
    TextEditingController input, {
    required bool liked,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SpyFieldLabel(
        palette: p,
        label: liked ? tr('Thích', 'Likes') : tr('Không thích', 'Dislikes'),
      ),
      if (items.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in items)
                Material(
                  color: p.textPrimary.withValues(
                    alpha: _editing == (item: item, liked: liked) ? 0.22 : 0.1,
                  ),
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Tooltip(
                          message: tr('Sửa $item', 'Edit $item'),
                          child: InkWell(
                            onTap: () => _edit(item, input, liked: liked),
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 44),
                              padding: const EdgeInsets.only(
                                left: 14,
                                right: 4,
                              ),
                              child: Align(
                                widthFactor: 1,
                                heightFactor: 1,
                                child: Text(
                                  item,
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: tr('Bỏ $item', 'Remove $item'),
                        onPressed: () => _remove(item),
                        iconSize: 18,
                        color: p.textSecondary,
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      SpyField(
        palette: p,
        controller: input,
        hint: liked
            ? tr('Thêm nghệ sĩ hoặc thể loại', 'Add an artist or genre')
            : tr('Thêm điều nên tránh', 'Add something to avoid'),
        maxLength: VesperMemory.maxChars,
        onSubmitted: (_) => _add(input, liked: liked),
        suffix: IconButton(
          tooltip: _editing?.liked == liked
              ? tr('Lưu', 'Save')
              : tr('Thêm', 'Add'),
          onPressed: () => _add(input, liked: liked),
          color: p.textPrimary,
          icon: Icon(
            _editing?.liked == liked ? Icons.check_rounded : Icons.add_rounded,
          ),
        ),
      ),
    ],
  );

  Widget _choice(
    SpyPalette p,
    String title,
    String text,
    bool on,
    ValueChanged<bool>? onChanged,
  ) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  text,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.4,
                    color: p.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Switch(
            value: on,
            onChanged: onChanged,
            activeThumbColor: p.onAccent,
            activeTrackColor: p.accent,
            inactiveThumbColor: p.textSecondary,
            inactiveTrackColor: p.surfaceElevated,
          ),
        ],
      ),
    ),
  );
}
