import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/vesper_chat.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/auth_modal.dart';
import 'package:spytify_ferrum/widgets/side_panel.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/vesper_figure.dart';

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

class _VesperPanelState extends State<_VesperPanel> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  bool _tall = false;

  /// Chưa chọn thì đứng cả người khi khung trò chuyện còn trống.
  bool? _fullBody;
  int _seen = 0;

  VesperChat get _chat => widget.controller.vesper;
  bool get _signedIn => widget.controller.authSession.authenticated;

  @override
  void initState() {
    super.initState();
    _seen = _chat.messages.length;
    _chat.addListener(_onChat);
    if (_signedIn) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_chat.check());
      });
    }
  }

  @override
  void dispose() {
    _chat.removeListener(_onChat);
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onChat() {
    if (_chat.messages.length == _seen) return;
    _seen = _chat.messages.length;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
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
              : (box.maxHeight * (_tall ? 0.58 : 0.32)).clamp(120.0, 520.0);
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
                child: ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(10, 12, 10, 8),
                  children: [
                    _Bubble(
                      palette: p,
                      text: tr(
                        'Kể tâm trạng, việc đang làm hay một bài bạn thích. Vesper ghép album cho.',
                        'Share a mood, what you are doing or a song you like. Vesper will build an album.',
                      ),
                    ),
                    if (trouble != null && _chat.messages.isEmpty)
                      _trouble(p, trouble)
                    else ...[
                      for (final m in _chat.messages) ...[
                        const SizedBox(height: 8),
                        _Bubble(palette: p, text: m.text, mine: m.mine),
                        if (m.album case final album?) ...[
                          const SizedBox(height: 8),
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
                      if (_chat.error case final error?) ...[
                        const SizedBox(height: 10),
                        _note(
                          p,
                          error,
                          _chat.messages.isNotEmpty && _chat.messages.last.mine
                              ? tr('Gửi lại', 'Send again')
                              : null,
                          _chat.retry,
                        ),
                      ],
                    ],
                  ],
                ),
              ),
              if (trouble == null) ...[
                if (!_chat.replying && !typing) _suggestions(p),
                _composer(p),
                if (_chat.tokensLeft case final left? when !typing)
                  _tokens(p, left),
              ],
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
            stops: [0.5, 1],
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
              thinking: _chat.replying,
              dancing: widget.controller.snapshot.isPlaying,
              fullBody: full,
              quiet: typing,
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
                            onTap: () => setState(() => _fullBody = value),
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
                    onTap: () => setState(() => _tall = !_tall),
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

  Widget _suggestions(SpyPalette p) {
    final hasAlbum = _chat.messages.any((m) => m.album != null);
    final ideas = hasAlbum
        ? [
            tr('Thêm nhạc Việt', 'More Vietnamese songs'),
            tr('Nhanh hơn', 'Faster'),
            tr('Êm hơn', 'Softer'),
          ]
        : [
            tr(
              'Mưa rồi, nghe gì buồn mà đừng sến',
              'Something sad for the rain',
            ),
            tr('Nhạc để tập trung', 'Music for focus'),
            tr('Lái xe đêm', 'Night drive'),
          ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Row(
        children: [
          for (final idea in ideas) ...[
            if (idea != ideas.first) const SizedBox(width: 6),
            SpySmallPill(
              label: idea,
              height: 44,
              background: SpySidePanel.fill(p),
              foreground: p.textPrimary,
              onTap: () => _send(idea),
            ),
          ],
        ],
      ),
    );
  }

  Widget _tokens(SpyPalette p, double left) {
    // Còn chút ít thì ghi 1%, để số 0 chỉ hiện khi đã hết hẳn.
    final percent = left == 0 ? 0 : (left * 100).round().clamp(1, 100);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Text(
        tr(
          'Còn $percent% token hôm nay, làm mới lúc 0 giờ (giờ Việt Nam)',
          '$percent% of today\'s tokens left, resets at midnight Vietnam time',
        ),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12, color: p.textSecondary),
      ),
    );
  }

  Widget _composer(SpyPalette p) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: SpySidePanel.fill(p),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: p.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: Row(
          children: [
            SpyRoundButton(
              tooltip: tr('Tìm nhạc giống bài đang nghe', 'Find similar music'),
              icon: Icons.add_rounded,
              background: Colors.transparent,
              foreground: p.textPrimary,
              onTap: widget.controller.snapshot.hasTrack
                  ? _askLikeCurrent
                  : null,
            ),
            Expanded(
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
            SpyRoundButton(
              tooltip: tr('Gửi', 'Send'),
              icon: Icons.arrow_forward_rounded,
              background: p.accent,
              foreground: p.onAccent,
              onTap: _chat.replying ? null : _send,
            ),
          ],
        ),
      ),
    ),
  );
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
                        tr(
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
