import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/l10n/app_strings.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/animated_popover.dart';
import 'package:spytify_ferrum/widgets/auth_modal.dart';
import 'package:spytify_ferrum/widgets/hover_impact.dart';
import 'package:spytify_ferrum/widgets/remote_modal.dart';
import 'package:spytify_ferrum/widgets/shell_metrics.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';

class SpyTopBar extends StatefulWidget {
  const SpyTopBar({super.key, required this.controller});

  final FerrumController controller;

  @override
  State<SpyTopBar> createState() => _SpyTopBarState();
}

class _SpyTopBarState extends State<SpyTopBar> {
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final LayerLink _searchLayerLink = LayerLink();
  OverlayEntry? _suggestOverlay;
  Timer? _suggestDebounce;
  List<String> _remoteSuggestions = [];
  int _highlightedSuggestIdx = -1;
  bool _maximized = false;

  late String _syncedQuery;

  /// Tìm từ trang khác, như chọn một thể loại, thì ô nhập hiện đúng từ khóa.
  @override
  void didUpdateWidget(covariant SpyTopBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final query = widget.controller.searchQuery;
    if (query == _syncedQuery) return;
    _syncedQuery = query;
    if (_searchCtrl.text.trim() != query) _searchCtrl.text = query;
  }

  @override
  void initState() {
    super.initState();
    _syncedQuery = widget.controller.searchQuery;
    _searchCtrl.text = _syncedQuery;
    HardwareKeyboard.instance.addHandler(_handleShortcut);
    _searchFocus.addListener(_onFocusChanged);
    _searchFocus.onKeyEvent = _handleSearchKeyEvent;
    Win32Bridge.isWindowMaximized().then((value) {
      if (mounted && value != _maximized) {
        setState(() => _maximized = value);
      }
    });
  }

  /// Ctrl K đưa con trỏ vào ô tìm kiếm từ bất kỳ trang nào.
  bool _handleShortcut(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.keyK ||
        !HardwareKeyboard.instance.isControlPressed ||
        !mounted ||
        !(ModalRoute.of(context)?.isCurrent ?? true)) {
      return false;
    }
    _searchFocus.requestFocus();
    _searchCtrl.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _searchCtrl.text.length,
    );
    return true;
  }

  void _onFocusChanged() {
    if (!mounted) return;
    if (_searchFocus.hasFocus) {
      _showSuggestOverlay();
    } else {
      Future<void>.delayed(const Duration(milliseconds: 140), () {
        if (mounted && !_searchFocus.hasFocus) {
          _removeSuggestOverlay();
        }
      });
    }
    setState(() {});
  }

  void _removeSuggestOverlay() {
    _highlightedSuggestIdx = -1;
    _suggestOverlay?.remove();
    _suggestOverlay = null;
  }

  List<String> _currentSuggestItems() {
    final query = _searchCtrl.text.trim();
    return query.isNotEmpty
        ? _buildPredictedKeywords(query)
        : widget.controller.searchHistory;
  }

  KeyEventResult _handleSearchKeyEvent(FocusNode node, KeyEvent event) {
    final isDownOrRepeat = event is KeyDownEvent || event is KeyRepeatEvent;
    if (!isDownOrRepeat) return KeyEventResult.ignored;
    final items = _currentSuggestItems();
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      if (items.isEmpty) return KeyEventResult.ignored;
      _highlightedSuggestIdx = (_highlightedSuggestIdx + 1) % items.length;
      if (_suggestOverlay == null) {
        _showSuggestOverlay();
      } else {
        _suggestOverlay!.markNeedsBuild();
      }
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      if (items.isEmpty) return KeyEventResult.ignored;
      _highlightedSuggestIdx = _highlightedSuggestIdx <= 0
          ? items.length - 1
          : _highlightedSuggestIdx - 1;
      if (_suggestOverlay == null) {
        _showSuggestOverlay();
      } else {
        _suggestOverlay!.markNeedsBuild();
      }
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent &&
        (event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter) &&
        _highlightedSuggestIdx >= 0 &&
        _highlightedSuggestIdx < items.length) {
      final term = items[_highlightedSuggestIdx];
      _searchCtrl.text = term;
      _searchCtrl.selection = TextSelection.collapsed(offset: term.length);
      _removeSuggestOverlay();
      _searchFocus.unfocus();
      _submitSearch(term);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape &&
        _suggestOverlay != null) {
      _removeSuggestOverlay();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _showSuggestOverlay() {
    if (_suggestOverlay != null) {
      _suggestOverlay!.markNeedsBuild();
      return;
    }
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;
    _suggestOverlay = OverlayEntry(builder: _buildSuggestDropdown);
    overlay.insert(_suggestOverlay!);
  }

  void _onSearchTextChanged(String raw) {
    _suggestDebounce?.cancel();
    _highlightedSuggestIdx = -1;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      _remoteSuggestions = [];
      _suggestOverlay?.markNeedsBuild();
      return;
    }
    _suggestOverlay?.markNeedsBuild();
    if (kIsWeb || !widget.controller.rustReady) return;
    _suggestDebounce = Timer(const Duration(milliseconds: 220), () async {
      final fetched = await _fetchYoutubeSuggestions(trimmed);
      if (!mounted || _searchCtrl.text.trim() != trimmed) return;
      _remoteSuggestions = fetched;
      _suggestOverlay?.markNeedsBuild();
    });
  }

  Future<List<String>> _fetchYoutubeSuggestions(String query) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final uri = Uri.https('suggestqueries.google.com', '/complete/search', {
        'client': 'firefox',
        'ds': 'yt',
        'q': query,
      });
      final req = await client.getUrl(uri);
      req.headers.set('Accept', 'application/json');
      final res = await req.close().timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) return const [];
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is List && decoded.length > 1 && decoded[1] is List) {
        return (decoded[1] as List)
            .map((e) => e.toString().trim())
            .where((s) => s.isNotEmpty)
            .take(8)
            .toList();
      }
    } catch (_) {
    } finally {
      client.close(force: true);
    }
    return const [];
  }

  List<String> _buildPredictedKeywords(String query) {
    final c = widget.controller;
    final lower = query.trim().toLowerCase();
    final seen = <String>{};
    final out = <String>[];

    void addCandidate(String raw) {
      final s = raw.trim();
      if (s.isEmpty) return;
      final key = s.toLowerCase();
      if (seen.add(key)) out.add(s);
    }

    for (final h in c.searchHistory) {
      if (h.toLowerCase().contains(lower)) addCandidate(h);
    }
    for (final r in _remoteSuggestions) {
      addCandidate(r);
    }
    for (final t in [...c.history, ...c.favorites, ...c.smartDjTracks]) {
      if (t.title.toLowerCase().contains(lower) ||
          t.artist.toLowerCase().contains(lower)) {
        addCandidate(t.title);
      }
      if (out.length >= 8) break;
    }
    return out.take(8).toList();
  }

  Widget _buildSuggestDropdown(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final query = _searchCtrl.text.trim();
    final isTyping = query.isNotEmpty;
    final items = isTyping ? _buildPredictedKeywords(query) : c.searchHistory;
    if (items.isEmpty && !isTyping) {
      return const SizedBox.shrink();
    }
    return Positioned(
      width: 420,
      child: CompositedTransformFollower(
        link: _searchLayerLink,
        showWhenUnlinked: false,
        offset: const Offset(0, ShellMetrics.topBarHeight + 8),
        child: Material(
          color: Colors.transparent,
          child: Container(
            constraints: const BoxConstraints(maxHeight: 300),
            decoration: BoxDecoration(
              color: p.dialogSurface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.borderStrong),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.48),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 10, 6),
                  child: Row(
                    children: [
                      Text(
                        isTyping ? tr('GỢI Ý TỪ KHÓA BÀI HÁT', 'SUGGESTIONS') : tr('LỊCH SỬ TÌM KIẾM', 'SEARCH HISTORY'),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.7,
                          color: p.textMuted,
                        ),
                      ),
                      const Spacer(),
                      if (!isTyping && c.searchHistory.isNotEmpty)
                        InkWell(
                          onTap: () {
                            c.clearSearchHistory();
                            _suggestOverlay?.markNeedsBuild();
                          },
                          borderRadius: BorderRadius.circular(6),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            child: Text(
                              tr('Xóa tất cả', 'Clear all'),
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: p.accent,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
                    child: Text(
                      tr('Nhấn Enter để tìm "$query"', 'Press Enter to search "$query"'),
                      style: TextStyle(fontSize: 12, color: p.textSecondary),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
                      itemCount: items.length,
                      itemBuilder: (ctx, idx) {
                        final term = items[idx];
                        final active = idx == _highlightedSuggestIdx;
                        return MouseRegion(
                          cursor: SystemMouseCursors.click,
                          onEnter: (_) {
                            if (_highlightedSuggestIdx != idx) {
                              _highlightedSuggestIdx = idx;
                              _suggestOverlay?.markNeedsBuild();
                            }
                          },
                          child: InkWell(
                            onTap: () {
                              _searchCtrl.text = term;
                              _searchCtrl.selection = TextSelection.collapsed(
                                offset: term.length,
                              );
                              _removeSuggestOverlay();
                              _searchFocus.unfocus();
                              _submitSearch(term);
                            },
                            borderRadius: BorderRadius.circular(8),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 110),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: active
                                    ? p.accent.withValues(alpha: 0.14)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: active
                                      ? p.accent.withValues(alpha: 0.35)
                                      : Colors.transparent,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    isTyping
                                        ? Icons.search_rounded
                                        : Icons.history_rounded,
                                    size: 15,
                                    color: active ? p.accent : p.textMuted,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      term,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: active
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                  ),
                                  if (!isTyping)
                                    InkWell(
                                      onTap: () {
                                        c.removeSearchHistoryItem(term);
                                        _suggestOverlay?.markNeedsBuild();
                                      },
                                      borderRadius: BorderRadius.circular(999),
                                      child: Padding(
                                        padding: const EdgeInsets.all(2),
                                        child: Icon(
                                          Icons.close_rounded,
                                          size: 13,
                                          color: p.textMuted,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _suggestDebounce?.cancel();
    _removeSuggestOverlay();
    HardwareKeyboard.instance.removeHandler(_handleShortcut);
    _searchFocus.removeListener(_onFocusChanged);
    _searchFocus.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _submitSearch(String raw) {
    _removeSuggestOverlay();
    final c = widget.controller;
    c.setSection(NavSection.search);
    c.search(raw);
  }

  void _openSearch() {
    widget.controller.setSection(NavSection.search);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  void _clearSearch() {
    _suggestDebounce?.cancel();
    _removeSuggestOverlay();
    _remoteSuggestions = [];
    _searchCtrl.clear();
    _searchFocus.unfocus();
    final c = widget.controller;
    if (c.section == NavSection.search) {
      c.search('');
    }
  }

  Future<void> _toggleMaximize() async {
    final maximized = await Win32Bridge.toggleMaximizeWindow();
    if (mounted && maximized != _maximized) {
      setState(() => _maximized = maximized);
    }
  }

  void _handleMenu(String action) {
    final c = widget.controller;
    switch (action) {
      case 'home':
        c.setSection(NavSection.home);
      case 'search':
        _openSearch();
      case 'spyjam':
        c.setSection(NavSection.spyjam);
      case 'albums':
        c.setLibraryTab(3);
      case 'local':
        c.setLibraryTab(2);
      case 'favorites':
        c.setLibraryTab(0);
      case 'settings':
        c.setSection(NavSection.settings);
      case 'theme':
        c.cycleThemeMode();
      case 'language':
        c.toggleLocale();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final sess = c.authSession;
    final strings = AppStrings.of(c.locale);
    final initial = sess.authenticated && sess.displayName.trim().isNotEmpty
        ? sess.displayName.trim()[0].toUpperCase()
        : 'S';
    if (!_searchFocus.hasFocus && _searchCtrl.text != c.searchQuery) {
      _searchCtrl.text = c.searchQuery;
    }

    Widget capsule(List<Widget> children) => _TopCapsule(
      controller: c,
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (_) => Win32Bridge.dragWindow(),
      onDoubleTap: _toggleMaximize,
      child: Padding(
        padding: const EdgeInsets.only(
          top: ShellMetrics.margin,
          right: ShellMetrics.margin,
          bottom: 12,
        ),
        child: SizedBox(
          height: ShellMetrics.topBarHeight,
          child: Row(
            children: [
              capsule([
                SizedBox(
                  width: 36,
                  height: 36,
                  child: PopupMenuButton<String>(
                    tooltip: 'Menu Spytify',
                    padding: EdgeInsets.zero,
                    iconSize: 18,
                    color: p.dialogSurface,
                    surfaceTintColor: Colors.transparent,
                    elevation: 16,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: p.borderStrong),
                    ),
                    onSelected: _handleMenu,
                    icon: SpyIcon('ellipsis', size: 18, color: p.textPrimary),
                    itemBuilder: (context) => [
                      _menuItem(p, 'home', 'audio-lines', strings.homeNav),
                      _menuItem(p, 'search', 'search', strings.search),
                      _menuItem(p, 'spyjam', 'spytify_mark', strings.spyjam),
                      PopupMenuItem<String>(
                        enabled: false,
                        height: 9,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Divider(height: 1, color: p.border),
                      ),
                      _menuItem(p, 'albums', 'layers', strings.myAlbums),
                      _menuItem(p, 'local', 'hard-drive', strings.localMusic),
                      _menuItem(p, 'favorites', 'heart', strings.favorites),
                      PopupMenuItem<String>(
                        enabled: false,
                        height: 9,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Divider(height: 1, color: p.border),
                      ),
                      _menuItem(p, 'settings', 'settings', strings.settings),
                      _menuItem(p, 'theme', 'palette', 'Đổi nhanh giao diện'),
                      _menuItem(
                        p,
                        'language',
                        'globe',
                        c.locale == 'vi' ? 'English (en)' : 'Tiếng Việt (vi)',
                      ),
                    ],
                  ),
                ),
                _TopCircleButton(
                  palette: p,
                  tooltip: tr('Quay lại', 'Back'),
                  icon: 'chevron-left',
                  size: 36,
                  iconSize: 18,
                  enabled: c.canGoBack,
                  onTap: c.goBack,
                ),
                _TopCircleButton(
                  palette: p,
                  tooltip: tr('Tiến lên', 'Forward'),
                  icon: 'chevron-right',
                  size: 36,
                  iconSize: 18,
                  enabled: c.canGoForward,
                  onTap: c.goForward,
                ),
              ]),
              const SizedBox(width: 12),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: _buildSearchField(p, strings),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              capsule([
                SpyHoverImpact(
                  scale: 1.05,
                  glowColor: c.remoteRunning
                      ? const Color(0xFF10B981)
                      : p.textMuted,
                  glowAlpha: c.remoteRunning ? 0.24 : 0.14,
                  glowBlur: 12,
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    onTap: () => showRemoteModal(context, c),
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.center,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _RemoteStatusDot(
                            online: c.remoteRunning,
                            offlineColor: p.textMuted,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Remote',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Builder(
                  builder: (langCtx) => SpyHoverImpact(
                    scale: 1.08,
                    glowColor: p.accent,
                    glowAlpha: 0.25,
                    glowBlur: 12,
                    circle: true,
                    child: Tooltip(
                      message: tr('Chọn ngôn ngữ', 'Language'),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () async {
                          final selected = await showSpyAnchoredPopover<String>(
                            anchorContext: langCtx,
                            palette: p,
                            alignRight: true,
                            minWidth: 196,
                            items: [
                              SpyPopoverItem<String>(
                                value: 'vi',
                                label: 'Tiếng Việt (VN)',
                                selected: c.locale == 'vi',
                                leading: Container(
                                  width: 24,
                                  height: 18,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: c.locale == 'vi'
                                        ? p.accent.withValues(alpha: 0.16)
                                        : p.surfaceElevated,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    'VN',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: c.locale == 'vi'
                                          ? p.accent
                                          : p.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                              SpyPopoverItem<String>(
                                value: 'en',
                                label: 'English (US)',
                                selected: c.locale == 'en',
                                leading: Container(
                                  width: 24,
                                  height: 18,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: c.locale == 'en'
                                        ? p.accent.withValues(alpha: 0.16)
                                        : p.surfaceElevated,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    'US',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: c.locale == 'en'
                                          ? p.accent
                                          : p.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                          if (selected != null) c.setLocale(selected);
                        },
                        child: Container(
                          width: 36,
                          height: 36,
                          alignment: Alignment.center,
                          child: SpyIcon(
                            'globe',
                            size: 18,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                SpyHoverImpact(
                  scale: 1.08,
                  glowColor: p.accent,
                  glowAlpha: 0.30,
                  glowBlur: 14,
                  circle: true,
                  child: InkWell(
                    onTap: () {
                      if (!sess.authenticated) {
                        showAuthModal(context, c);
                      } else {
                        c.setSection(NavSection.settings);
                      }
                    },
                    borderRadius: BorderRadius.circular(999),
                    child: Tooltip(
                      message: sess.authenticated
                          ? sess.displayName
                          : 'Đăng nhập Spytify Cloud',
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: p.surfaceElevated,
                          border: Border.all(color: p.borderStrong),
                        ),
                        clipBehavior: Clip.antiAlias,
                        alignment: Alignment.center,
                        child: _buildTopBarAvatar(c, p, sess, initial),
                      ),
                    ),
                  ),
                ),
              ]),
              const SizedBox(width: 12),
              capsule([
                _WindowControlButton(
                  palette: p,
                  tooltip: tr('Thu nhỏ xuống khay (chạy nền)', 'Minimize to tray'),
                  icon: 'minus',
                  iconSize: 14,
                  onTap: Win32Bridge.hideToTray,
                ),
                _WindowControlButton(
                  palette: p,
                  tooltip: _maximized ? tr('Khôi phục cửa sổ', 'Restore window') : tr('Phóng to', 'Maximize'),
                  icon: _maximized ? 'copy' : 'square',
                  iconSize: _maximized ? 12 : 12,
                  rotation: _maximized ? 3.14159 : 0,
                  onTap: _toggleMaximize,
                ),
                _WindowControlButton(
                  palette: p,
                  tooltip: c.minimizeToTray ? tr('Thu xuống nền', 'Hide to tray') : tr('Đóng ứng dụng', 'Close app'),
                  icon: 'close',
                  iconSize: 16,
                  danger: true,
                  onTap: () => c.minimizeToTray
                      ? Win32Bridge.hideToTray()
                      : Win32Bridge.closeWindow(),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  static final Map<String, Uint8List> _avatarDataUriCache = {};

  static Uint8List? _decodeAvatarDataUri(String source) {
    final clean = source.trim();
    final cached = _avatarDataUriCache[clean];
    if (cached != null) return cached;
    final comma = clean.indexOf(',');
    if (comma < 0) return null;
    try {
      final bytes = base64Decode(clean.substring(comma + 1));
      if (_avatarDataUriCache.length > 24) {
        _avatarDataUriCache.remove(_avatarDataUriCache.keys.first);
      }
      _avatarDataUriCache[clean] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Widget _buildTopBarAvatar(
    FerrumController c,
    SpyPalette p,
    dynamic sess,
    String initial,
  ) {
    final bool authed = sess.authenticated == true;
    final fallback = authed && sess.displayName.trim().isNotEmpty
        ? Text(
            initial,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: p.textSecondary,
            ),
          )
        : SpyIcon('user', size: 16, color: p.textMuted);
    if (!authed) return fallback;
    final avatar = c.profileAvatarPath?.trim();
    if (avatar != null && avatar.isNotEmpty) {
      if (avatar.startsWith('data:image/')) {
        final bytes = _decodeAvatarDataUri(avatar);
        if (bytes != null) {
          return ClipOval(
            child: Image.memory(
              bytes,
              width: 32,
              height: 32,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.high,
              errorBuilder: (_, _, _) => fallback,
              cacheWidth: 128,
            ),
          );
        }
        return fallback;
      }
      if (avatar.startsWith('http://') || avatar.startsWith('https://')) {
        return ClipOval(
          child: Image.network(
            avatar,
            width: 32,
            height: 32,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.high,
            errorBuilder: (_, _, _) => fallback,
            cacheWidth: 128,
          ),
        );
      }
      final file = File(avatar);
      if (file.existsSync()) {
        return ClipOval(
          child: Image.file(
            file,
            width: 32,
            height: 32,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.high,
            errorBuilder: (_, _, _) => fallback,
            cacheWidth: 128,
          ),
        );
      }
    }
    return fallback;
  }

  PopupMenuItem<String> _menuItem(
    SpyPalette p,
    String value,
    String icon,
    String label,
  ) {
    return PopupMenuItem<String>(
      value: value,
      height: 36,
      child: Row(
        children: [
          SpyIcon(icon, size: 16, color: p.textSecondary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: p.textPrimary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField(SpyPalette p, AppStrings strings) {
    return CompositedTransformTarget(
      link: _searchLayerLink,
      child: _TopCapsule(
        key: const ValueKey('topbar-search'),
        controller: widget.controller,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _searchFocus.requestFocus,
          // Chặn kéo cửa sổ khi người dùng bôi đen chữ trong ô.
          onPanStart: (_) {},
          child: Row(
            children: [
              const SizedBox(width: 12),
              SpyIcon('search', size: 17, color: p.textPrimary),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  focusNode: _searchFocus,
                  onChanged: _onSearchTextChanged,
                  onSubmitted: _submitSearch,
                  style: TextStyle(fontSize: 15, color: p.textPrimary),
                  decoration: InputDecoration(
                    hintText: strings.searchHint,
                    hintStyle: TextStyle(fontSize: 15, color: p.textMuted),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
              ListenableBuilder(
                listenable: _searchCtrl,
                builder: (context, _) => _searchCtrl.text.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          'Ctrl K',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: p.textSecondary,
                          ),
                        ),
                      )
                    : IconButton(
                        tooltip: tr('Xóa ô tìm kiếm', 'Clear search'),
                        onPressed: _clearSearch,
                        padding: EdgeInsets.zero,
                        icon: SpyIcon('x', size: 16, color: p.textSecondary),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Viên kính chứa một nhóm nút trên thanh trên.
class _TopCapsule extends StatelessWidget {
  const _TopCapsule({super.key, required this.controller, required this.child});

  final FerrumController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: ShellMetrics.topBarHeight,
      child: SpyGlass(
        palette: controller.palette,
        blurEnabled: !controller.profile.lowPowerEffects,
        radius: ShellMetrics.topBarHeight / 2,
        rim: 6,
        child: Material(type: MaterialType.transparency, child: child),
      ),
    );
  }
}

class _TopCircleButton extends StatefulWidget {
  const _TopCircleButton({
    required this.palette,
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.enabled = true,
    this.size = 32,
    this.iconSize = 16,
  });

  final SpyPalette palette;
  final String tooltip;
  final String icon;
  final VoidCallback onTap;
  final bool enabled;
  final double size;
  final double iconSize;

  @override
  State<_TopCircleButton> createState() => _TopCircleButtonState();
}

class _TopCircleButtonState extends State<_TopCircleButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final enabled = widget.enabled;
    final hovered = _hovered && enabled;
    final background = hovered ? p.border : Colors.transparent;
    final foreground = enabled ? p.textPrimary : p.textMuted;
    return Tooltip(
      message: widget.tooltip,
      child: Opacity(
        opacity: enabled ? 1 : 0.5,
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: enabled ? widget.onTap : null,
            child: AnimatedScale(
              scale: hovered ? 1.07 : 1.0,
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOutCubic,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  color: background,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: SpyIcon(
                  widget.icon,
                  size: widget.iconSize,
                  color: foreground,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WindowControlButton extends StatefulWidget {
  const _WindowControlButton({
    required this.palette,
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.iconSize = 14,
    this.rotation = 0,
    this.danger = false,
  });

  final SpyPalette palette;
  final String tooltip;
  final String icon;
  final Future<void> Function() onTap;
  final double iconSize;
  final double rotation;
  final bool danger;

  @override
  State<_WindowControlButton> createState() => _WindowControlButtonState();
}

class _WindowControlButtonState extends State<_WindowControlButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: InkWell(
          onTap: () {
            widget.onTap();
          },
          borderRadius: BorderRadius.circular(20),
          hoverColor: widget.danger
              ? const Color(0xFFE81123)
              : (p.isLight ? const Color(0x14000000) : const Color(0x1AFFFFFF)),
          child: Container(
            width: 42,
            height: 40,
            alignment: Alignment.center,
            child: Transform.rotate(
              angle: widget.rotation,
              child: SpyIcon(
                widget.icon,
                size: widget.iconSize,
                color: _hovered && widget.danger ? Colors.white : p.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RemoteStatusDot extends StatefulWidget {
  const _RemoteStatusDot({required this.online, required this.offlineColor});

  final bool online;
  final Color offlineColor;

  @override
  State<_RemoteStatusDot> createState() => _RemoteStatusDotState();
}

class _RemoteStatusDotState extends State<_RemoteStatusDot> {
  Timer? _blinkTimer;
  bool _bright = true;

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant _RemoteStatusDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.online != widget.online) {
      _syncTimer();
    }
  }

  void _syncTimer() {
    if (widget.online) {
      _blinkTimer?.cancel();
      _blinkTimer = null;
      _bright = true;
    } else {
      _blinkTimer ??= Timer.periodic(const Duration(milliseconds: 900), (_) {
        if (!mounted) return;
        setState(() => _bright = !_bright);
      });
    }
  }

  @override
  void dispose() {
    _blinkTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.online) {
      return Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(
          color: const Color(0xFF10B981),
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF10B981).withValues(alpha: 0.65),
              blurRadius: 6,
            ),
          ],
        ),
      );
    }
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 520),
      curve: Curves.easeInOut,
      opacity: _bright ? 0.92 : 0.28,
      child: Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(
          color: widget.offlineColor,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}
