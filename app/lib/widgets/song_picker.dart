import 'dart:async';

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/track_table.dart';

/// Các bài đang chọn, theo id và đúng thứ tự người dùng bấm.
typedef PickedSongs = Map<String, TrackItem>;

/// Ô tìm bài dùng chung cho cửa sổ tạo album và thêm bài: tìm trên YouTube,
/// SoundCloud, Audius hoặc lấy từ kho nhạc.
class SongPicker extends StatefulWidget {
  const SongPicker({
    super.key,
    required this.controller,
    required this.picked,
    required this.onChanged,
    this.excludedIds = const {},
    this.enabled = true,
    this.scrolls = false,
  });

  final FerrumController controller;
  final PickedSongs picked;
  final VoidCallback onChanged;

  /// Các bài album đã có, nên không hiện lại.
  final Set<String> excludedIds;
  final bool enabled;

  /// Danh sách tự cuộn; ngược lại thì cuộn cùng cả hộp thoại.
  final bool scrolls;

  @override
  State<SongPicker> createState() => _SongPickerState();
}

class _SongPickerState extends State<SongPicker> {
  static const _library = 'library';

  /// Hộp thoại cuộn cả khối nên chỉ dựng chừng này dòng một lúc.
  static const _inlineRows = 20;

  FerrumController get _c => widget.controller;

  final _query = TextEditingController();
  late final List<TrackItem> _own = _ownSongs();
  late String _source = _own.isEmpty ? 'all' : _library;
  List<TrackItem> _found = const [];
  Timer? _wait;
  int _request = 0;
  bool _loading = false;
  String? _error;

  List<TrackItem> _ownSongs() {
    final seen = {...widget.excludedIds};
    return [
      for (final track in [..._c.localTracks, ..._c.favorites, ..._c.history])
        if (seen.add(track.id)) track,
    ];
  }

  String get _text => _query.text.trim();

  @override
  void dispose() {
    _wait?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _pickSource(String source) {
    setState(() => _source = source);
    _refresh();
  }

  void _refresh({bool now = false}) {
    _wait?.cancel();
    final request = ++_request;
    final online = _text.isNotEmpty && _source != _library;
    setState(() {
      _error = null;
      _loading = online;
      if (!online) _found = const [];
    });
    if (!online) return;
    if (now) {
      unawaited(_search(request));
    } else {
      // Chờ người dùng ngừng gõ rồi mới tìm.
      _wait = Timer(
        const Duration(milliseconds: 450),
        () => unawaited(_search(request)),
      );
    }
  }

  Future<void> _search(int request) async {
    try {
      final found = await _c.searchSongs(_text, source: _source);
      if (!mounted || request != _request) return;
      setState(() {
        _found = found;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _error = tr(
          'Chưa tìm được. Kiểm tra mạng rồi thử lại.',
          "Couldn't search. Check your connection and try again.",
        );
      });
    }
  }

  void _toggle(TrackItem track) {
    if (widget.picked.remove(track.id) == null) widget.picked[track.id] = track;
    widget.onChanged();
  }

  List<TrackItem> get _visible {
    if (_found.isNotEmpty) {
      return [
        for (final track in _found)
          if (!widget.excludedIds.contains(track.id)) track,
      ];
    }
    if (_source != _library && _text.isNotEmpty) return const [];
    final text = _text.toLowerCase();
    return [
      for (final track in _own)
        if (track.title.toLowerCase().contains(text) ||
            track.artist.toLowerCase().contains(text))
          track,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final p = _c.palette;
    final visible = _visible;
    final Widget results;
    if (_loading) {
      results = Padding(
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Center(
          child: SizedBox.square(
            dimension: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: p.textPrimary,
            ),
          ),
        ),
      );
    } else if (visible.isEmpty) {
      results = Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(
          _error ?? _emptyNote,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15, height: 1.4, color: p.textSecondary),
        ),
      );
    } else if (widget.scrolls) {
      results = Flexible(
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: visible.length,
          itemBuilder: (_, index) => _row(p, visible[index]),
        ),
      );
    } else {
      results = Column(
        children: [
          for (final track in visible.take(_inlineRows)) _row(p, track),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _query,
          enabled: widget.enabled,
          onChanged: (_) => _refresh(),
          onSubmitted: (_) => _refresh(now: true),
          textInputAction: TextInputAction.search,
          style: TextStyle(fontSize: 15, color: p.textPrimary),
          decoration: spyFieldDecoration(
            p,
            hint: tr('Tìm bài hoặc ca sĩ', 'Search songs or artists'),
            prefix: Icon(Icons.search_rounded, color: p.textSecondary),
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (id, label) in [
                (_library, tr('Kho nhạc', 'Library')),
                ('all', tr('Mọi nguồn', 'All sources')),
                ('youtube', 'YouTube'),
                ('soundcloud', 'SoundCloud'),
                ('audius', 'Audius'),
              ])
                SpyChoicePill(
                  palette: p,
                  label: label,
                  selected: _source == id,
                  onTap: () => _pickSource(id),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        results,
      ],
    );
  }

  String get _emptyNote {
    if (_text.isNotEmpty) {
      return tr('Không có bài nào khớp.', 'No matching songs.');
    }
    if (_source == _library) {
      return tr(
        'Kho nhạc chưa có bài nào. Chọn một nguồn ở trên để tìm.',
        'Your library has no songs yet. Choose a source above to search.',
      );
    }
    return tr(
      'Gõ tên bài hoặc ca sĩ để tìm.',
      'Type a song or artist to search.',
    );
  }

  Widget _row(SpyPalette p, TrackItem track) {
    final checked = widget.picked.containsKey(track.id);
    final toggle = widget.enabled ? () => _toggle(track) : null;
    final from = switch (track.source) {
      TrackSource.youTube => 'YouTube',
      TrackSource.soundCloud => 'SoundCloud',
      TrackSource.audius => 'Audius',
      _ => null,
    };
    return Material(
      key: ValueKey(track.id),
      type: MaterialType.transparency,
      child: InkWell(
        onTap: toggle,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          height: 60,
          child: Row(
            children: [
              buildTrackArtwork(
                url: track.coverArt,
                palette: p,
                size: 44,
                radius: 13,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SongTitleAndNote(
                  palette: p,
                  title: track.title,
                  note: [
                    if (track.artist.isNotEmpty) track.artist,
                    ?from,
                  ].join(', '),
                ),
              ),
              Checkbox(
                value: checked,
                onChanged: toggle == null ? null : (_) => toggle(),
                activeColor: p.accent,
                checkColor: p.onAccent,
                side: BorderSide(color: p.textSecondary, width: 1.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SongTitleAndNote extends StatelessWidget {
  const SongTitleAndNote({
    super.key,
    required this.palette,
    required this.title,
    required this.note,
    this.highlighted = false,
  });

  final SpyPalette palette;
  final String title;
  final String note;

  /// Bài đang phát, tên hiện bằng màu nhấn.
  final bool highlighted;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: highlighted ? palette.accent : palette.textPrimary,
        ),
      ),
      Text(
        note,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 14, color: palette.textSecondary),
      ),
    ],
  );
}
