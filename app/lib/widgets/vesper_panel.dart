import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/scheduler.dart';
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/vesper_chat.dart';
import 'package:spytify_ferrum/state/vesper_memory.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/auth_modal.dart';
import 'package:spytify_ferrum/widgets/side_panel.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/vesper_figure.dart';
import 'package:spytify_ferrum/widgets/vesper_notebook.dart';
import 'package:spytify_ferrum/widgets/vesper_picker.dart';
import 'package:spytify_ferrum/widgets/vesper_quota.dart';
import 'package:spytify_ferrum/widgets/vesper_wardrobe.dart';

Future<void> showVesperPanel(
  BuildContext context,
  FerrumController controller,
) => showDialog<void>(
  context: context,
  barrierColor: SpySidePanel.barrier(context),
  builder: (_) => _VesperPanel(controller: controller),
);

class _VesperPanel extends StatefulWidget {
  const _VesperPanel({required this.controller});

  final FerrumController controller;

  @override
  State<_VesperPanel> createState() => _VesperPanelState();
}

class _VesperPanelState extends State<_VesperPanel>
    with SingleTickerProviderStateMixin {
  final _input = TextEditingController();
  final _focus = FocusNode();
  late final _scroll = ScrollController(
    initialScrollOffset: _chat.readingAt ?? 0,
  );
  bool _tall = false;

  /// Chưa chọn thì đứng cả người khi khung trò chuyện còn trống.
  bool? _fullBody;

  /// Số lần Vesper tạo dáng, xem [VesperFigure.poses].
  int _poses = 0;
  int _seen = 0;

  /// Chạy từ 0 đến 1 khi chữ của [_typing] hiện dần. Nằm ở đây chứ không ở bong
  /// bóng, để cuộn đi cuộn lại hay mở lại khung thì chữ không chạy lần nữa.
  late final AnimationController _typer;
  VesperMessage? _typing;

  /// Danh sách bám theo tin mới nhất, thôi bám khi người dùng cuộn lên.
  late bool _follow = _chat.readingAt == null;

  /// Đang xem tin cũ thì hiện nút về tin mới nhất.
  late final _away = ValueNotifier(!_follow);

  VesperChat get _chat => widget.controller.vesper;
  bool get _signedIn => widget.controller.authSession.authenticated;

  @override
  void initState() {
    super.initState();
    _seen = _chat.messages.length;
    _typer = AnimationController(vsync: this)
      ..addListener(_followText)
      ..addStatusListener((status) {
        if (status.isCompleted) setState(_stopTyping);
      });
    _chat.addListener(_onChat);
    _jumpToEnd();
    if (_signedIn) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_chat.check());
      });
    }
  }

  @override
  void dispose() {
    _chat.removeListener(_onChat);
    _typer.dispose();
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    _away.dispose();
    super.dispose();
  }

  void _onChat() {
    final messages = _chat.messages;
    if (messages.length == _seen) return;
    final added = messages.length > _seen;
    _seen = messages.length;
    setState(() {
      _stopTyping();
      if (!added) return;
      if (messages.last.mine) {
        _follow = true;
      } else if (!MediaQuery.disableAnimationsOf(context)) {
        _startTyping(messages.last);
      }
    });
    _scrollToEnd();
  }

  void _startTyping(VesperMessage message) {
    // 60 ký tự mỗi giây, câu dài thì nhanh hơn để không ai phải chờ lâu.
    final ms = (message.text.characters.length * 1000 / 60).clamp(1, 2500);
    _typing = message;
    _typer
      ..duration = Duration(milliseconds: ms.round())
      ..forward(from: 0);
  }

  void _stopTyping() {
    if (_typing == null) return;
    _typing = null;
    _typer.stop();
    // Thẻ album vừa hiện ra bên dưới.
    _scrollToEnd();
  }

  void _followText() {
    if (!_follow || !_scroll.hasClients) return;
    // Đang cuộn êm xuống tin mới thì để nó chạy xong.
    if (_scroll.position.isScrollingNotifier.value) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_follow || !_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      if (_scroll.offset < end) _scroll.jumpTo(end);
    });
  }

  bool _onScroll(ScrollNotification scroll) {
    if (scroll.depth != 0) return false;
    if (scroll is UserScrollNotification) {
      if (scroll.direction == ScrollDirection.forward) _follow = false;
    } else if (scroll.metrics.extentAfter < 8 &&
        _scroll.position.userScrollDirection == ScrollDirection.reverse) {
      _follow = true;
    }
    _away.value = !_follow && scroll.metrics.extentAfter > 8;
    _chat.readingAt = _away.value ? scroll.metrics.pixels : null;
    return false;
  }

  /// Nhảy thẳng tới tin mới nhất. Chiều dài danh sách lúc đầu chỉ là ước lượng,
  /// nên nhảy lại vài khung hình cho tới khi chạm đáy.
  void _jumpToEnd([int tries = 5]) {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_follow || !_scroll.hasClients) return;
      final position = _scroll.position;
      if (position.extentAfter < 1 || tries == 0) return;
      _scroll.jumpTo(position.maxScrollExtent);
      _jumpToEnd(tries - 1);
      SchedulerBinding.instance.scheduleFrame();
    });
  }

  void _backToLatest() {
    _follow = true;
    _away.value = false;
    _chat.readingAt = null;
    _jumpToEnd();
    SchedulerBinding.instance.scheduleFrame();
  }

  void _scrollToEnd() {
    if (!_follow) return;
    SchedulerBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !_follow || !_scroll.hasClients) return;
      await _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
      // Chiều dài danh sách lúc đầu chỉ là ước lượng, nên tới nơi còn thiếu thì
      // cuộn nốt, để nút dưới cùng không bị khuất.
      if (mounted) _followText();
    });
  }

  void _send([String? text]) {
    final message = (text ?? _input.text).trim();
    if (message.isEmpty || _chat.replying) return;
    _input.clear();
    unawaited(_chat.send(message));
  }

  void _askLikeCurrent() {
    final snap = widget.controller.snapshot;
    _input.text = tr(
      'Tìm nhạc giống bài ${snap.title} của ${snap.artist}',
      'Find music like ${snap.title} by ${snap.artist}',
    );
    _focus.requestFocus();
  }

  void _accept(VesperAlbum album) {
    _chat.accept(album);
    // Thẻ album cao hơn thẻ hỏi, nên cuộn theo nếu nó ở cuối.
    if (identical(album, _chat.messages.last.album)) _scrollToEnd();
  }

  /// Hỏi một lần, sau khi Vesper đã trả lời và không có thẻ nào khác đang chờ.
  bool get _asksTaste =>
      _chat.tasteAllowed == true &&
      _chat.memory.taste == null &&
      !_chat.replying &&
      _typing == null &&
      _chat.askShareFor == null &&
      _chat.messages.any((m) => !m.mine) &&
      _chat.messages.last.album?.offer != VesperOffer.waiting;

  void _openNotebook() =>
      unawaited(showVesperNotebook(context, widget.controller.palette, _chat));

  void _rate(VesperMessage message, bool good) {
    unawaited(_chat.rate(message, good));
    if (identical(message, _chat.messages.last)) _scrollToEnd();
  }

  Future<void> _play(VesperAlbum album) async {
    final tracks = await _chat.resolve(album);
    if (tracks.isEmpty) return;
    await widget.controller.playTrack(tracks.first, queue: tracks);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.controller, _chat]),
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    // Bàn phím đang mở thì thu ảnh lại, nhường chỗ cho tin nhắn.
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    final trouble = _signedIn ? _chat.trouble : VesperTrouble.signedOut;
    return SpySidePanel(
      controller: c,
      child: LayoutBuilder(
        builder: (context, box) {
          final full = !typing && (_fullBody ?? _chat.messages.isEmpty);
          final banner = typing
              ? 96.0
              : full
              ? box.maxHeight * (_tall ? 0.8 : 0.58)
              : (box.maxHeight * (_tall ? 0.58 : 0.38)).clamp(120.0, 520.0);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                height: banner,
                child: _banner(p, full: full, typing: typing),
              ),
              Expanded(
                child: _LatestButton(
                  palette: p,
                  away: _away,
                  onTap: _backToLatest,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _onScroll,
                    child: ListView(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(10, 12, 10, 8),
                      children: [
                        _Bubble(
                          palette: p,
                          text: tr(
                            'Mình là Vesper. Hôm nay bạn muốn nghe gì?',
                            "I'm Vesper. What do you want to hear today?",
                          ),
                        ),
                        if (trouble != null && _chat.messages.isEmpty)
                          _trouble(p, trouble)
                        else ...[
                          for (final m in _chat.messages) ...[
                            const SizedBox(height: 8),
                            if (identical(m, _typing))
                              _TypingBubble(
                                palette: p,
                                text: m.text,
                                progress: _typer,
                                onSkip: () => setState(_stopTyping),
                              )
                            else
                              _Bubble(palette: p, text: m.text, mine: m.mine),
                            if (!identical(m, _typing)) ...[
                              if (m.learned case final learned?)
                                _Learned(
                                  palette: p,
                                  learned: learned,
                                  onTap: _openNotebook,
                                ),
                              // Chỉ câu mới nhất mới mời chấm, để khung chat không rối.
                              if (m.canRate &&
                                  (m.liked != null ||
                                      identical(m, _chat.messages.last)))
                                _Rating(
                                  palette: p,
                                  liked: m.liked,
                                  onRate: (good) => _rate(m, good),
                                ),
                              if (identical(m, _chat.askShareFor))
                                _Ask(
                                  palette: p,
                                  title: tr(
                                    'Chia sẻ đoạn này để Vesper tốt hơn?',
                                    'Share this to improve Vesper?',
                                  ),
                                  text: tr(
                                    'Spytify lưu vài tin quanh câu này, bỏ tên và thông tin liên hệ nhận ra được, không kèm tài khoản. Lần sau bấm 👍 👎 sẽ tự gửi. Tắt hoặc xóa trong sổ nhớ.',
                                    'Spytify keeps the few messages around this reply, without the names and contact details it recognises or your account. Later 👍 👎 send on their own. Turn it off or delete them in the notebook.',
                                  ),
                                  yes: tr('Chia sẻ', 'Share'),
                                  no: tr('Không', 'No'),
                                  onAnswer: _chat.answerShare,
                                ),
                            ],
                            if (m.album case final album?
                                when !identical(m, _typing) &&
                                    album.offer != VesperOffer.declined) ...[
                              const SizedBox(height: 8),
                              if (album.offer == VesperOffer.waiting)
                                _AlbumOffer(
                                  palette: p,
                                  album: album,
                                  onSelectSize: (size) =>
                                      _chat.selectSize(album, size),
                                  onAccept: () => _accept(album),
                                  onDecline: () => _chat.decline(album),
                                )
                              else
                                _AlbumCard(
                                  palette: p,
                                  album: album,
                                  pinned: _chat.isPinned(album.title),
                                  onPlay: () => _play(album),
                                  onPin: () => _chat.isPinned(album.title)
                                      ? _chat.unpin(album.title)
                                      : _chat.pin(album),
                                ),
                            ],
                          ],
                          if (_chat.replying) ...[
                            const SizedBox(height: 8),
                            _Bubble(
                              palette: p,
                              text: tr('Đang dò sóng…', 'Tuning in…'),
                              quiet: true,
                            ),
                          ],
                          if (_asksTaste)
                            _Ask(
                              palette: p,
                              title: tr(
                                'Cho mình xem gu nhạc của bạn nha?',
                                'Can I see your music taste?',
                              ),
                              text: tr(
                                'Mình sẽ biết nghệ sĩ bạn hay nghe và tên các album của bạn để chọn nhạc hợp hơn. Chúng được gửi tới AI khi bạn nhắn tin, trừ bài trong máy và bài SoundCloud.',
                                "I'd know the artists you play most and your album names, to pick better music. They go to the AI when you message me, except songs on your device and SoundCloud songs.",
                              ),
                              yes: tr('Cho xem', 'Allow'),
                              no: tr('Thôi', 'Not now'),
                              onAnswer: (yes) => _chat.memory.taste = yes,
                            ),
                          if (_chat.error case final error?) ...[
                            const SizedBox(height: 10),
                            _note(
                              p,
                              error,
                              _chat.canRetry
                                  ? tr('Gửi lại', 'Send again')
                                  : null,
                              _chat.retry,
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              if (trouble == null) _composer(p, phoneKeyboard: typing),
            ],
          );
        },
      ),
    );
  }

  Widget _banner(SpyPalette p, {required bool full, required bool typing}) {
    final shade = Colors.black.withValues(alpha: 0.55);
    const dusk = IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0.68, 1],
            colors: [Color(0x00000000), Color(0xCC000000)],
          ),
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(30),
      child: ColoredBox(
        color: p.accent,
        child: Stack(
          fit: StackFit.expand,
          children: [
            VesperFigure(
              key: const ValueKey('vesper'),
              outfit: widget.controller.vesperOutfit,
              chibi: widget.controller.vesperStyle.chibiInChat,
              lost: _chat.error != null,
              thinking: _chat.replying,
              dancing: widget.controller.snapshot.isPlaying,
              fullBody: full,
              quiet: typing,
              poses: _poses,
            ),
            if (!full && !typing) dusk,
            if (!full && !typing)
              Positioned(
                left: 16,
                bottom: 12,
                right: 16,
                child: IgnorePointer(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(
                          'Vesper-07, điệp viên săn nhạc',
                          'Vesper-07, music spy',
                        ),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (!typing)
              Positioned(
                top: 8,
                left: 8,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: shade,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Row(
                      children: [
                        for (final (value, label) in [
                          (false, tr('Nửa người', 'Half')),
                          (true, tr('Cả người', 'Full body')),
                        ])
                          SpySmallPill(
                            label: label,
                            background: full == value
                                ? Colors.white
                                : Colors.transparent,
                            foreground: full == value
                                ? Colors.black
                                : Colors.white,
                            selected: full == value,
                            onTap: () => setState(() {
                              _fullBody = value;
                              if (!value) _poses++;
                            }),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            Positioned(
              top: 8,
              right: 8,
              child: Row(
                children: [
                  SpyRoundButton(
                    tooltip: _tall
                        ? tr('Thu nhỏ Vesper', 'Make Vesper smaller')
                        : tr('Phóng to Vesper', 'Make Vesper bigger'),
                    icon: _tall
                        ? Icons.close_fullscreen_rounded
                        : Icons.open_in_full_rounded,
                    background: shade,
                    foreground: Colors.white,
                    onTap: () => setState(() {
                      _tall = !_tall;
                      if (_tall && !full) _poses++;
                    }),
                  ),
                  const SizedBox(width: 8),
                  SpyRoundButton(
                    tooltip: tr('Đóng', 'Close'),
                    icon: Icons.close_rounded,
                    background: shade,
                    foreground: Colors.white,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            if (!typing)
              Positioned(
                top: 60,
                right: 8,
                child: Row(
                  spacing: 8,
                  children: [
                    SpyRoundButton(
                      tooltip: tr('Trang phục của Vesper', "Vesper's outfits"),
                      icon: Icons.checkroom_rounded,
                      background: shade,
                      foreground: Colors.white,
                      onTap: () => unawaited(
                        showVesperWardrobe(context, widget.controller),
                      ),
                    ),
                    if (_signedIn)
                      SpyRoundButton(
                        tooltip: tr('Sổ nhớ của Vesper', "Vesper's notebook"),
                        icon: Icons.menu_book_rounded,
                        background: shade,
                        foreground: Colors.white,
                        onTap: _openNotebook,
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _trouble(SpyPalette p, VesperTrouble trouble) {
    final (text, action) = switch (trouble) {
      VesperTrouble.signedOut => (
        tr(
          'Đăng nhập để nhờ Vesper tìm nhạc theo tâm trạng của bạn.',
          'Sign in and Vesper will find music for your mood.',
        ),
        tr('Đăng nhập', 'Sign in'),
      ),
      VesperTrouble.notInvited => (
        tr(
          'Vesper trò chuyện với tài khoản Premium. Tài khoản này chưa có Premium.',
          "Vesper chats with Premium accounts. This account doesn't have Premium.",
        ),
        null,
      ),
      VesperTrouble.offline => (
        tr(
          'Vesper chưa lên sóng. Thử lại sau nhé.',
          'Vesper is off the air right now. Try again later.',
        ),
        tr('Thử lại', 'Try again'),
      ),
    };
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: _note(
        p,
        text,
        action,
        trouble == VesperTrouble.signedOut
            ? () async {
                await showAuthModal(context, widget.controller);
                if (mounted && _signedIn) await _chat.check();
              }
            : _chat.check,
        busy: _chat.checking,
      ),
    );
  }

  Widget _note(
    SpyPalette p,
    String text,
    String? action,
    VoidCallback onTap, {
    bool busy = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          text,
          style: TextStyle(fontSize: 15, height: 1.45, color: p.textSecondary),
        ),
        if (action != null) ...[
          const SizedBox(height: 10),
          SpyPillButton(
            palette: p,
            label: action,
            height: 44,
            busy: busy,
            onTap: onTap,
          ),
        ],
      ],
    ),
  );

  Widget _composer(SpyPalette p, {required bool phoneKeyboard}) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: SpySidePanel.fill(p),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: p.border),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
              child: TextField(
                controller: _input,
                focusNode: _focus,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
                style: TextStyle(fontSize: 16, color: p.textPrimary),
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  hintText: tr('Nhắn cho Vesper', 'Message Vesper'),
                  hintStyle: TextStyle(fontSize: 16, color: p.textSecondary),
                ),
              ),
            ),
            Row(
              children: [
                SpyRoundButton(
                  tooltip: tr(
                    'Tìm nhạc giống bài đang nghe',
                    'Find similar music',
                  ),
                  icon: Icons.add_rounded,
                  background: Colors.transparent,
                  foreground: p.textPrimary,
                  onTap: widget.controller.snapshot.hasTrack
                      ? _askLikeCurrent
                      : null,
                ),
                const SizedBox(width: 2),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: VesperPickerButton(
                      palette: p,
                      outfit: widget.controller.vesperOutfit,
                      effort: _chat.effort,
                      onTap: () => showVesperPicker(context, widget.controller),
                    ),
                  ),
                ),
                if (!phoneKeyboard)
                  if (_chat.tokensLeft case final left?) ...[
                    const SizedBox(width: 4),
                    VesperQuota(
                      palette: p,
                      left: left,
                      resetsAt: _chat.tokensResetAt,
                      compact: true,
                    ),
                  ],
                const SizedBox(width: 4),
                SpyRoundButton(
                  tooltip: tr('Gửi', 'Send'),
                  icon: Icons.arrow_forward_rounded,
                  background: p.accent,
                  foreground: p.onAccent,
                  onTap: _chat.replying ? null : _send,
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

/// Câu trả lời đang hiện dần. Trình đọc màn hình nhận cả câu ngay, chạm vào thì
/// hiện đủ.
class _TypingBubble extends StatelessWidget {
  const _TypingBubble({
    required this.palette,
    required this.text,
    required this.progress,
    required this.onSkip,
  });

  final SpyPalette palette;
  final String text;
  final Animation<double> progress;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    // Cắt theo ký tự nhìn thấy, để dấu tiếng Việt và emoji không vỡ đôi.
    final letters = text.characters;
    final count = letters.length;
    return Semantics(
      label: text,
      child: ExcludeSemantics(
        child: GestureDetector(
          onTap: onSkip,
          child: AnimatedBuilder(
            animation: progress,
            builder: (context, _) => _Bubble(
              palette: palette,
              text: letters.take((progress.value * count).ceil()).toString(),
            ),
          ),
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.palette,
    required this.text,
    this.mine = false,
    this.quiet = false,
  });

  final SpyPalette palette;
  final String text;
  final bool mine;
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    const round = Radius.circular(22);
    const tight = Radius.circular(6);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: mine ? p.textPrimary : SpySidePanel.fill(p),
            borderRadius: BorderRadius.only(
              topLeft: round,
              topRight: round,
              bottomLeft: mine ? round : tight,
              bottomRight: mine ? tight : round,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Text(
              text,
              style: TextStyle(
                fontSize: 16,
                height: 1.4,
                color: mine
                    ? p.canvas
                    : quiet
                    ? p.textSecondary
                    : p.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Báo ngay điều vừa được ghi, để không có gì bị nhớ trong im lặng.
/// Nút về tin mới nhất, nổi ở góc dưới danh sách khi đang xem tin cũ.
class _LatestButton extends StatelessWidget {
  const _LatestButton({
    required this.palette,
    required this.away,
    required this.onTap,
    required this.child,
  });

  final SpyPalette palette;
  final ValueListenable<bool> away;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(child: child),
      Positioned(
        right: 12,
        bottom: 8,
        child: ValueListenableBuilder(
          valueListenable: away,
          builder: (context, show, _) => show
              ? SpyRoundButton(
                  tooltip: tr('Tới tin mới nhất', 'Go to latest message'),
                  icon: Icons.arrow_downward_rounded,
                  background: palette.accent,
                  foreground: palette.onAccent,
                  onTap: onTap,
                )
              : const SizedBox.shrink(),
        ),
      ),
    ],
  );
}

class _Learned extends StatelessWidget {
  const _Learned({
    required this.palette,
    required this.learned,
    required this.onTap,
  });

  final SpyPalette palette;
  final VesperLearned learned;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final parts = [
      if (learned.name case final name?)
        tr('tên bạn là $name', 'your name is $name'),
      if (learned.likes.isNotEmpty)
        tr(
          'thích ${learned.likes.join(', ')}',
          'you like ${learned.likes.join(', ')}',
        ),
      if (learned.dislikes.isNotEmpty)
        tr(
          'không thích ${learned.dislikes.join(', ')}',
          "you don't like ${learned.dislikes.join(', ')}",
        ),
      if (learned.forgotten.isNotEmpty)
        tr(
          'bỏ ${learned.forgotten.join(', ')}',
          'removed ${learned.forgotten.join(', ')}',
        ),
    ];
    return Align(
      alignment: Alignment.centerLeft,
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.menu_book_rounded,
                    size: 16,
                    color: p.textSecondary,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      '${tr('Đã ghi vào sổ', 'Noted')}: ${parts.join('; ')}',
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.35,
                        color: p.textSecondary,
                      ),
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

class _Rating extends StatelessWidget {
  const _Rating({
    required this.palette,
    required this.liked,
    required this.onRate,
  });

  final SpyPalette palette;
  final bool? liked;
  final ValueChanged<bool> onRate;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Row(
      children: [
        for (final (good, on, off, label) in [
          (
            true,
            Icons.thumb_up_rounded,
            Icons.thumb_up_outlined,
            tr('Câu này hay', 'Good reply'),
          ),
          (
            false,
            Icons.thumb_down_rounded,
            Icons.thumb_down_outlined,
            tr('Câu này chưa hay', 'Bad reply'),
          ),
        ])
          Semantics(
            selected: liked == good,
            child: SpyRoundButton(
              tooltip: label,
              icon: liked == good ? on : off,
              iconSize: 18,
              background: Colors.transparent,
              foreground: liked == good ? p.textPrimary : p.textSecondary,
              onTap: () => onRate(good),
            ),
          ),
      ],
    );
  }
}

/// Một câu hỏi xin phép nằm trong khung trò chuyện.
class _Ask extends StatelessWidget {
  const _Ask({
    required this.palette,
    required this.title,
    required this.text,
    required this.yes,
    required this.no,
    required this.onAnswer,
  });

  final SpyPalette palette;
  final String title;
  final String text;
  final String yes;
  final String no;
  final ValueChanged<bool> onAnswer;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: SpySidePanel.fill(p),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: p.borderStrong),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                text,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (label, answer) in [(yes, true), (no, false)])
                    SpyPillButton(
                      palette: p,
                      label: label,
                      height: 44,
                      onTap: () => onAnswer(answer),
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

/// Vesper hỏi trước khi ghép album. Chưa tìm bản nghe nào ở bước này.
class _AlbumOffer extends StatelessWidget {
  const _AlbumOffer({
    required this.palette,
    required this.album,
    required this.onSelectSize,
    required this.onAccept,
    required this.onDecline,
  });

  final SpyPalette palette;
  final VesperAlbum album;
  final ValueChanged<int> onSelectSize;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final hasSizes = album.sizes.isNotEmpty;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: SpySidePanel.fill(p),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: p.borderStrong),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    album.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: spyDisplayStyle(p, size: 20).copyWith(height: 1.1),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    hasSizes
                        ? tr('Bạn muốn mấy bài?', 'How many songs?')
                        : tr(
                            '${album.picks.length} bài',
                            '${album.picks.length} songs',
                          ),
                    style: TextStyle(fontSize: 14, color: p.textSecondary),
                  ),
                ],
              ),
            ),
            if (hasSizes) ...[
              const SizedBox(height: 8),
              SpySegments<int>(
                palette: p,
                value: album.size,
                options: [for (final s in album.sizes) (s, '$s')],
                semanticsLabel: (s, _) => tr('$s bài', '$s songs'),
                onChanged: onSelectSize,
              ),
            ],
            if (album.premiumSongs case final max?) ...[
              const SizedBox(height: 8),
              Text(
                tr(
                  'Premium ghép được tới $max bài.',
                  'Premium albums go up to $max songs.',
                ),
                style: TextStyle(fontSize: 14, color: p.textSecondary),
              ),
            ],
            const SizedBox(height: 10),
            // Khung hẹp hay chữ to thì nút phụ xuống dòng, không bị cắt chữ.
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                SpyPillButton(
                  palette: p,
                  label: tr('Ghép album', 'Make the album'),
                  primary: true,
                  height: 44,
                  onTap: onAccept,
                ),
                SpyPillButton(
                  palette: p,
                  label: tr('Thôi', 'Not now'),
                  height: 44,
                  onTap: onDecline,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AlbumCard extends StatelessWidget {
  const _AlbumCard({
    required this.palette,
    required this.album,
    required this.pinned,
    required this.onPlay,
    required this.onPin,
  });

  final SpyPalette palette;
  final VesperAlbum album;
  final bool pinned;
  final VoidCallback onPlay;
  final VoidCallback onPin;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final tracks = album.tracks;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: SpySidePanel.fill(p),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: p.borderStrong),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (tracks != null) ...[
                  VesperCover(palette: p, tracks: tracks, size: 76),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        album.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: spyDisplayStyle(
                          p,
                          size: 24,
                        ).copyWith(height: 1.1),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        album.finding
                            ? tr(
                                'Đang tìm ${album.foundProgress}/${album.picks.length} bài',
                                'Finding ${album.foundProgress} of ${album.picks.length} songs',
                              )
                            : tr(
                                '${tracks?.length ?? album.picks.length} bài',
                                '${tracks?.length ?? album.picks.length} songs',
                              ),
                        style: TextStyle(fontSize: 14, color: p.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final pick in album.picks.take(3))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(
                  pick.artist.isEmpty
                      ? pick.title
                      : '${pick.title}, ${pick.artist}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: p.textSecondary),
                ),
              ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: SpyPillButton(
                    palette: p,
                    label: tr('Nghe', 'Play'),
                    icon: Icons.play_arrow_rounded,
                    primary: true,
                    height: 44,
                    busy: album.finding,
                    onTap: onPlay,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SpyPillButton(
                    palette: p,
                    label: pinned ? tr('Bỏ ghim', 'Unpin') : tr('Ghim', 'Pin'),
                    icon: Icons.push_pin_rounded,
                    height: 44,
                    onTap: album.finding ? null : onPin,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Bìa ghép từ bốn bài đầu của album Vesper.
class VesperCover extends StatelessWidget {
  const VesperCover({
    super.key,
    required this.palette,
    required this.tracks,
    required this.size,
  });

  final SpyPalette palette;
  final List<TrackItem> tracks;
  final double size;

  @override
  Widget build(BuildContext context) {
    Widget art(TrackItem t) =>
        SpyArt(palette: palette, url: t.coverArt, label: t.title, radius: 0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.22),
      child: SizedBox.square(
        dimension: size,
        child: tracks.length < 4
            ? art(tracks.first)
            : GridView.count(
                crossAxisCount: 2,
                padding: EdgeInsets.zero,
                physics: const NeverScrollableScrollPhysics(),
                children: [for (final t in tracks.take(4)) art(t)],
              ),
      ),
    );
  }
}

/// Chấm in báo sau lưng Vesper, to dần về phía góc dưới.
