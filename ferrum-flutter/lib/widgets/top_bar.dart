import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/l10n/app_strings.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/auth_modal.dart';
import 'package:spytify_ferrum/widgets/remote_modal.dart';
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
  bool _maximized = false;
  bool _searchExpanded = false;
  NavSection _lastSection = NavSection.home;

  @override
  void initState() {
    super.initState();
    _lastSection = widget.controller.section;
    _searchExpanded = _lastSection == NavSection.search;
    widget.controller.addListener(_onControllerChanged);
    _searchFocus.addListener(_onFocusChanged);
    Win32Bridge.isWindowMaximized().then((value) {
      if (mounted && value != _maximized) {
        setState(() => _maximized = value);
      }
    });
  }

  void _onControllerChanged() {
    final section = widget.controller.section;
    if (section == _lastSection) return;
    _lastSection = section;
    if (mounted) {
      setState(() => _searchExpanded = section == NavSection.search);
    }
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
    _suggestOverlay?.remove();
    _suggestOverlay = null;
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
      width: 480,
      child: CompositedTransformFollower(
        link: _searchLayerLink,
        showWhenUnlinked: false,
        offset: const Offset(0, 38),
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
                        isTyping ? 'GỢI Ý TỪ KHÓA BÀI HÁT' : 'LỊCH SỬ TÌM KIẾM',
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
                              'Xóa tất cả',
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
                      'Nhấn Enter để tìm "$query"',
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
                        return InkWell(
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
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  isTyping
                                      ? Icons.search_rounded
                                      : Icons.history_rounded,
                                  size: 15,
                                  color: p.textMuted,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    term,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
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
  void didUpdateWidget(covariant SpyTopBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    _suggestDebounce?.cancel();
    _removeSuggestOverlay();
    widget.controller.removeListener(_onControllerChanged);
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
    setState(() => _searchExpanded = true);
    widget.controller.setSection(NavSection.search);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  void _collapseSearch() {
    _suggestDebounce?.cancel();
    _removeSuggestOverlay();
    _remoteSuggestions = [];
    _searchCtrl.clear();
    _searchFocus.unfocus();
    setState(() => _searchExpanded = false);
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
    final expanded = _searchExpanded || _searchFocus.hasFocus;
    if (!_searchFocus.hasFocus && _searchCtrl.text != c.searchQuery) {
      _searchCtrl.text = c.searchQuery;
    }

    final bar = Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: p.chrome,
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: Row(
        children: [
          // Left: menu + back / forward
          SizedBox(
            width: 32,
            height: 32,
            child: PopupMenuButton<String>(
              tooltip: 'Menu Spytify',
              padding: EdgeInsets.zero,
              iconSize: 16,
              color: p.surface,
              onSelected: _handleMenu,
              icon: SpyIcon('ellipsis', size: 16, color: p.textSecondary),
              itemBuilder: (context) => [
                _menuItem(p, 'home', 'audio-lines', strings.homeNav),
                _menuItem(p, 'search', 'search', strings.search),
                _menuItem(p, 'spyjam', 'spytify_mark', strings.spyjam),
                const PopupMenuDivider(),
                _menuItem(p, 'albums', 'layers', strings.myAlbums),
                _menuItem(p, 'local', 'hard-drive', strings.localMusic),
                _menuItem(p, 'favorites', 'heart', strings.favorites),
                const PopupMenuDivider(),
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
          const SizedBox(width: 6),
          _TopCircleButton(
            palette: p,
            tooltip: 'Quay lại',
            icon: 'chevron-left',
            size: 28,
            iconSize: 16,
            idleBackground: p.isLight
                ? const Color(0x0D000000)
                : const Color(0x0DFFFFFF),
            enabled: c.canGoBack,
            onTap: c.goBack,
          ),
          const SizedBox(width: 4),
          _TopCircleButton(
            palette: p,
            tooltip: 'Tiến lên',
            icon: 'chevron-right',
            size: 28,
            iconSize: 16,
            idleBackground: p.isLight
                ? const Color(0x0D000000)
                : const Color(0x0DFFFFFF),
            enabled: c.canGoForward,
            onTap: c.goForward,
          ),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onPanStart: (_) => Win32Bridge.dragWindow(),
                    onDoubleTap: _toggleMaximize,
                  ),
                ),
                Positioned(
                  left: MediaQuery.sizeOf(context).width / 2 - 420,
                  top: 0,
                  bottom: 0,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 540),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Row(
                          mainAxisSize: expanded
                              ? MainAxisSize.max
                              : MainAxisSize.min,
                          children: [
                            _TopCircleButton(
                              palette: p,
                              tooltip: 'Trang chủ Spytify',
                              icon: 'home',
                              iconSize: 16,
                              selected: c.section == NavSection.home,
                              idleBackground: p.isLight
                                  ? p.surfaceElevated
                                  : const Color(0xFF1F1F26),
                              onTap: () => c.setSection(NavSection.home),
                            ),
                            const SizedBox(width: 8),
                            if (expanded)
                              Expanded(
                                child: _buildSearchPill(context, p, strings),
                              )
                            else
                              _TopCircleButton(
                                palette: p,
                                tooltip: 'Tìm kiếm (Bấm để mở)',
                                icon: 'search',
                                iconSize: 15,
                                idleBackground: p.isLight
                                    ? p.surfaceElevated
                                    : const Color(0xFF1F1F26),
                                onTap: _openSearch,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          // Right: remote / language / profile
          InkWell(
            onTap: () => showRemoteModal(context, c),
            borderRadius: BorderRadius.circular(999),
            child: Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: p.isLight
                    ? const Color(0x14000000)
                    : const Color(0x17FFFFFF),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: p.isLight
                      ? const Color(0x1F000000)
                      : const Color(0x1AFFFFFF),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      color: Color(0xFF10B981),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Remote',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
          PopupMenuButton<String>(
            tooltip: 'Chọn ngôn ngữ',
            offset: const Offset(0, 38),
            color: p.dialogSurface,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: p.border),
            ),
            onSelected: c.setLocale,
            itemBuilder: (context) => [
              PopupMenuItem<String>(
                value: 'vi',
                height: 38,
                child: Row(
                  children: [
                    const Text('🇻🇳', style: TextStyle(fontSize: 13)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Tiếng Việt (VN)',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: c.locale == 'vi'
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: c.locale == 'vi' ? p.accent : p.textPrimary,
                        ),
                      ),
                    ),
                    if (c.locale == 'vi')
                      Icon(Icons.check_rounded, size: 15, color: p.accent),
                  ],
                ),
              ),
              PopupMenuItem<String>(
                value: 'en',
                height: 38,
                child: Row(
                  children: [
                    const Text('🇺🇸', style: TextStyle(fontSize: 13)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'English (US)',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: c.locale == 'en'
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: c.locale == 'en' ? p.accent : p.textPrimary,
                        ),
                      ),
                    ),
                    if (c.locale == 'en')
                      Icon(Icons.check_rounded, size: 15, color: p.accent),
                  ],
                ),
              ),
            ],
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: p.isLight
                    ? const Color(0x0D000000)
                    : const Color(0x0DFFFFFF),
                border: Border.all(
                  color: p.isLight
                      ? const Color(0x14000000)
                      : const Color(0x14FFFFFF),
                ),
              ),
              alignment: Alignment.center,
              child: SpyIcon('globe', size: 15, color: p.textSecondary),
            ),
          ),
          const SizedBox(width: 4),
          InkWell(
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
          const SizedBox(width: 8),
          _WindowControlButton(
            palette: p,
            tooltip: 'Thu nhỏ xuống khay (chạy nền)',
            icon: 'minus',
            iconSize: 14,
            onTap: Win32Bridge.hideToTray,
          ),
          _WindowControlButton(
            palette: p,
            tooltip: _maximized ? 'Khôi phục cửa sổ' : 'Phóng to',
            icon: _maximized ? 'copy' : 'square',
            iconSize: _maximized ? 12 : 12,
            rotation: _maximized ? 3.14159 : 0,
            onTap: _toggleMaximize,
          ),
          _WindowControlButton(
            palette: p,
            tooltip: c.minimizeToTray ? 'Thu xuống nền' : 'Đóng ứng dụng',
            icon: 'close',
            iconSize: 16,
            danger: true,
            onTap: () => c.minimizeToTray
                ? Win32Bridge.hideToTray()
                : Win32Bridge.closeWindow(),
          ),
        ],
      ),
    );
    final draggableBar = GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (_) => Win32Bridge.dragWindow(),
      child: bar,
    );
    if (!p.isGlass) return draggableBar;
    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: draggableBar,
      ),
    );
  }

  Widget _buildTopBarAvatar(
    FerrumController c,
    SpyPalette p,
    dynamic sess,
    String initial,
  ) {
    final avatar = c.profileAvatarPath?.trim();
    final fallback = sess.authenticated && sess.displayName.trim().isNotEmpty
        ? Text(
            initial,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: p.textSecondary,
            ),
          )
        : SpyIcon('user', size: 16, color: p.textMuted);
    if (avatar != null && avatar.isNotEmpty) {
      if (avatar.startsWith('http://') || avatar.startsWith('https://')) {
        return ClipOval(
          child: Image.network(
            avatar,
            width: 32,
            height: 32,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.high,
            errorBuilder: (_, _, _) => fallback,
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

  Widget _buildSearchPill(
    BuildContext context,
    SpyPalette p,
    AppStrings strings,
  ) {
    return CompositedTransformTarget(
      link: _searchLayerLink,
      child: Container(
        key: const ValueKey('expanded-search'),
        height: 32,
        decoration: BoxDecoration(
          color: p.isLight ? const Color(0xFFFFFFFF) : const Color(0xFF1F1F26),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: p.isLight ? p.border : const Color(0x1FFFFFFF),
          ),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 32,
              height: 32,
              child: Center(
                child: SpyIcon('search', size: 14, color: p.textSecondary),
              ),
            ),
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                focusNode: _searchFocus,
                onChanged: _onSearchTextChanged,
                onSubmitted: _submitSearch,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: p.textPrimary,
                ),
                decoration: InputDecoration(
                  hintText: strings.searchHint,
                  hintStyle: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: p.textMuted,
                  ),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
            Container(width: 1, height: 14, color: p.border),
            SizedBox(
              width: 24,
              height: 24,
              child: IconButton(
                tooltip: 'Thu gọn ô tìm kiếm',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                onPressed: _collapseSearch,
                icon: SpyIcon('x', size: 14, color: p.textMuted),
              ),
            ),
            SizedBox(
              width: 24,
              height: 24,
              child: IconButton(
                tooltip: 'Khám phá / Browse',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                onPressed: () {
                  widget.controller.search('');
                  widget.controller.setSection(NavSection.search);
                },
                icon: SpyIcon('layers', size: 14, color: p.textMuted),
              ),
            ),
            const SizedBox(width: 6),
          ],
        ),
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
    this.selected = false,
    this.enabled = true,
    this.size = 32,
    this.iconSize = 16,
    this.idleBackground,
  });

  final SpyPalette palette;
  final String tooltip;
  final String icon;
  final VoidCallback onTap;
  final bool selected;
  final bool enabled;
  final double size;
  final double iconSize;
  final Color? idleBackground;

  @override
  State<_TopCircleButton> createState() => _TopCircleButtonState();
}

class _TopCircleButtonState extends State<_TopCircleButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final selected = widget.selected;
    final enabled = widget.enabled;
    final hovered = _hovered && enabled;
    final background = selected
        ? Colors.white
        : (hovered
              ? (p.isLight
                    ? p.surfaceElevated
                    : p.accent.withValues(alpha: 0.16))
              : (widget.idleBackground ?? Colors.transparent));
    final foreground = selected
        ? const Color(0xFF09090B)
        : (enabled ? (hovered ? p.textPrimary : p.textSecondary) : p.textMuted);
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
                  border: Border.all(
                    color: hovered && !selected
                        ? p.accent.withValues(alpha: 0.42)
                        : Colors.transparent,
                  ),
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
          hoverColor: widget.danger
              ? const Color(0xFFE81123)
              : (p.isLight ? const Color(0x14000000) : const Color(0x1AFFFFFF)),
          child: Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            child: Transform.rotate(
              angle: widget.rotation,
              child: SpyIcon(
                widget.icon,
                size: widget.iconSize,
                color: _hovered ? Colors.white : p.textMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
