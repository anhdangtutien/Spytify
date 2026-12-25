part of '../spyjam_screen.dart';

/// Người gửi có thể dùng một trong hai ngôn ngữ.
final _nowPlaying = RegExp('🎵 (Đang nghe|Now playing):');

class _MessageTile extends StatefulWidget {
  const _MessageTile({
    required this.message,
    required this.palette,
    required this.onReply,
    this.controller,
    this.avatarUrl,
    this.roleBadge,
    this.pinned = false,
    this.onTogglePin,
  });

  final SpyJamMessageDto message;
  final SpyPalette palette;
  final VoidCallback onReply;
  final FerrumController? controller;
  final String? avatarUrl;
  final String? roleBadge;
  final bool pinned;
  final VoidCallback? onTogglePin;

  @override
  State<_MessageTile> createState() => _MessageTileState();
}

class _MessageTileState extends State<_MessageTile> {
  bool _hovered = false;

  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final p = widget.palette;
    final handle = message.senderName.trim().toLowerCase().replaceAll(
      RegExp(r'\s+'),
      '',
    );
    final roleBadge = widget.roleBadge?.trim();
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: _hovered
              ? p.surfaceElevated.withValues(alpha: 0.35)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            spyJamGlassTooltip(
              palette: p,
              message: message.senderName,
              hint: tr(
                '@$handle • Thành viên SpyJam',
                '@$handle • Spy Jam member',
              ),
              child: _SpyAvatar(
                palette: p,
                name: message.senderName,
                url: widget.avatarUrl,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: spyJamGlassTooltip(
                                palette: p,
                                message: message.senderName,
                                hint: tr(
                                  '@$handle • Thành viên SpyJam',
                                  '@$handle • Spy Jam member',
                                ),
                                child: Text(
                                  message.senderName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                            if (roleBadge != null && roleBadge.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: p.surfaceElevated,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  trRole(roleBadge),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.4,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(width: 8),
                            Text(
                              _chatTimeLabel(message.createdAt),
                              style: TextStyle(
                                fontSize: 14,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      AnimatedOpacity(
                        duration: const Duration(milliseconds: 120),
                        opacity: _hovered || widget.pinned ? 1.0 : 0.0,
                        child: IgnorePointer(
                          ignoring: !_hovered && !widget.pinned,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (widget.onTogglePin != null)
                                SizedBox(
                                  width: 32,
                                  height: 32,
                                  child: IconButton(
                                    tooltip: widget.pinned
                                        ? tr(
                                            'Bỏ ghim tin nhắn',
                                            'Unpin message',
                                          )
                                        : tr('Ghim tin nhắn', 'Pin message'),
                                    onPressed: widget.onTogglePin,
                                    padding: EdgeInsets.zero,
                                    iconSize: 18,
                                    color: widget.pinned
                                        ? p.accent
                                        : p.textSecondary,
                                    icon: Icon(
                                      widget.pinned
                                          ? Icons.push_pin_rounded
                                          : Icons.push_pin_outlined,
                                    ),
                                  ),
                                ),
                              if (_hovered)
                                SizedBox(
                                  width: 32,
                                  height: 32,
                                  child: IconButton(
                                    tooltip: tr('Trả lời', 'Reply'),
                                    onPressed: widget.onReply,
                                    padding: EdgeInsets.zero,
                                    iconSize: 18,
                                    color: p.textSecondary,
                                    icon: const Icon(Icons.reply_rounded),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (message.replyPreview != null &&
                      message.replyPreview!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: p.surfaceElevated.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.reply_rounded,
                            size: 16,
                            color: p.textMuted,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              message.replyPreview!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                color: p.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 4),
                  Builder(
                    builder: (context) {
                      final nowPlaying = _nowPlaying.matchAsPrefix(
                        message.body,
                      );
                      if (nowPlaying != null) {
                        final payload = message.body
                            .substring(nowPlaying.end)
                            .trim();
                        final albumSplit = payload.split(' · ');
                        final mainPart = albumSplit.first.trim();
                        final albumName = albumSplit.length > 1
                            ? albumSplit.sublist(1).join(' · ').trim()
                            : '';
                        final dashParts = mainPart.split(' — ');
                        final trackTitle = dashParts.first.trim();
                        final trackArtist = dashParts.length > 1
                            ? dashParts.sublist(1).join(' — ').trim()
                            : '';
                        return Container(
                          margin: const EdgeInsets.only(top: 2),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: p.surfaceElevated.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: p.accent.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                alignment: Alignment.center,
                                child: Icon(
                                  Icons.music_note_rounded,
                                  size: 18,
                                  color: p.accent,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Flexible(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      trackTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    if (trackArtist.isNotEmpty ||
                                        albumName.isNotEmpty)
                                      Text(
                                        [
                                          if (trackArtist.isNotEmpty)
                                            trackArtist,
                                          if (albumName.isNotEmpty) albumName,
                                        ].join(' · '),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 14,
                                          color: p.textSecondary,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Tooltip(
                                message: tr('Phát bài hát', 'Play song'),
                                child: Material(
                                  color: p.accent,
                                  shape: const CircleBorder(),
                                  child: InkWell(
                                    customBorder: const CircleBorder(),
                                    onTap: () {
                                      final ctrl = widget.controller;
                                      if (ctrl == null) return;
                                      final query = trackArtist.isNotEmpty
                                          ? '$trackTitle $trackArtist'
                                          : trackTitle;
                                      ctrl.setSection(NavSection.search);
                                      ctrl.search(query);
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.all(6),
                                      child: Icon(
                                        Icons.play_arrow_rounded,
                                        size: 16,
                                        color: p.onAccent,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }
                      final body = message.body.trim();
                      if (body.length > 420 ||
                          '\n'.allMatches(body).length > 7) {
                        return _LongMessageCard(
                          palette: p,
                          body: body,
                          expanded: _expanded,
                          onToggle: () =>
                              setState(() => _expanded = !_expanded),
                        );
                      }
                      return Text(
                        message.body,
                        style: TextStyle(
                          fontSize: 16,
                          height: 1.5,
                          color: p.textPrimary,
                        ),
                      );
                    },
                  ),
                  Builder(
                    builder: (context) {
                      var img =
                          (message.imageUrl != null &&
                              (message.imageUrl!.startsWith('http://') ||
                                  message.imageUrl!.startsWith('https://')))
                          ? message.imageUrl
                          : null;
                      img ??= _extractChatImageUrl(message.body);
                      if (img == null) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: 360,
                            maxHeight: 240,
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: Image.network(
                              img,
                              fit: BoxFit.cover,
                              filterQuality: FilterQuality.high,
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.shrink(),
                              cacheWidth: 800,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  if (message.sharedAlbumTitle != null &&
                      message.sharedAlbumTitle!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: p.accent.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.album_rounded, size: 16, color: p.accent),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              tr(
                                '${message.sharedAlbumTitle} (${message.sharedAlbumCount} bài)',
                                '${message.sharedAlbumTitle} (${message.sharedAlbumCount} songs)',
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Tooltip(
                            message: tr('Phát Album', 'Play album'),
                            child: Material(
                              color: p.accent,
                              shape: const CircleBorder(),
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: () async {
                                  final ctrl = widget.controller;
                                  if (ctrl == null) return;
                                  final title = message.sharedAlbumTitle!;
                                  AlbumSummary? matched;
                                  for (final a in ctrl.albums) {
                                    if (a.name.trim().toLowerCase() ==
                                        title.trim().toLowerCase()) {
                                      matched = a;
                                      break;
                                    }
                                  }
                                  if (matched != null && ctrl.rustReady) {
                                    try {
                                      final tracks = await rust
                                          .libraryAlbumGetTracks(
                                            albumId: matched.id,
                                          );
                                      if (tracks.isNotEmpty) {
                                        await ctrl.playTrack(
                                          tracks.first,
                                          queue: tracks,
                                        );
                                        return;
                                      }
                                    } catch (_) {}
                                  }
                                  ctrl.setSection(NavSection.search);
                                  ctrl.search(title);
                                },
                                child: Padding(
                                  padding: const EdgeInsets.all(5),
                                  child: Icon(
                                    Icons.play_arrow_rounded,
                                    size: 14,
                                    color: p.onAccent,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (message.reactions.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: message.reactions
                          .map(
                            (r) => Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: p.isLight
                                    ? p.surfaceElevated
                                    : const Color(0x26FFFFFF),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: p.border),
                              ),
                              child: Text(
                                r,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tin dài thành thẻ có tiêu đề, bấm để đọc hết.
class _LongMessageCard extends StatelessWidget {
  const _LongMessageCard({
    required this.palette,
    required this.body,
    required this.expanded,
    required this.onToggle,
  });

  final SpyPalette palette;
  final String body;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final firstBreak = body.indexOf('\n');
    // Dòng đầu ngắn thì coi là tiêu đề.
    final hasTitle = firstBreak > 0 && firstBreak <= 80;
    final title = hasTitle ? body.substring(0, firstBreak).trim() : null;
    final rest = hasTitle ? body.substring(firstBreak).trim() : body;
    return Container(
      margin: const EdgeInsets.only(top: 4),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        borderRadius: BorderRadius.circular(20),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: p.accent, width: 4)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (title != null) ...[
                Text(title, style: spyDisplayStyle(p, size: 24)),
                const SizedBox(height: 6),
              ],
              Text(
                rest,
                maxLines: expanded ? null : 5,
                overflow: expanded ? null : TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  height: 1.5,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: onToggle,
                style: FilledButton.styleFrom(
                  backgroundColor: p.textPrimary,
                  foregroundColor: p.canvas,
                  minimumSize: const Size(0, 44),
                  shape: const StadiumBorder(),
                ),
                child: Text(
                  expanded
                      ? tr('Thu gọn', 'Show less')
                      : tr('Xem đầy đủ', 'View full size'),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
