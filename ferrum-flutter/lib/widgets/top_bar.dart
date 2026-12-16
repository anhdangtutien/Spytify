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
    if (mounted) setState(() {});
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
    widget.controller.removeListener(_onControllerChanged);
    _searchFocus.removeListener(_onFocusChanged);
    _searchFocus.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _submitSearch(String raw) {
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

    return Container(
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
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: (_) => Win32Bridge.dragWindow(),
              onDoubleTap: _toggleMaximize,
              child: Center(
                child: expanded
                    ? ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 580),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Row(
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
                              Flexible(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 500,
                                  ),
                                  child: _buildSearchPill(context, p, strings),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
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
                          Align(
                            key: const ValueKey('collapsed-search'),
                            alignment: Alignment.center,
                            child: _TopCircleButton(
                              palette: p,
                              tooltip: 'Tìm kiếm (Bấm để mở)',
                              icon: 'search',
                              iconSize: 14,
                              idleBackground: p.isLight
                                  ? p.surfaceElevated
                                  : const Color(0xFF1F1F26),
                              onTap: _openSearch,
                            ),
                          ),
                        ],
                      ),
              ),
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
          _TopCircleButton(
            palette: p,
            tooltip: 'Chọn ngôn ngữ',
            icon: 'globe',
            iconSize: 14,
            onTap: c.toggleLocale,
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
                alignment: Alignment.center,
                child: sess.authenticated && sess.displayName.trim().isNotEmpty
                    ? Text(
                        initial,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: p.textSecondary,
                        ),
                      )
                    : SpyIcon('user', size: 16, color: p.textMuted),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _WindowControlButton(
            palette: p,
            tooltip: 'Thu nhỏ',
            icon: 'minus',
            iconSize: 14,
            onTap: Win32Bridge.minimizeWindow,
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
            tooltip: 'Đóng ứng dụng',
            icon: 'close',
            iconSize: 16,
            danger: true,
            onTap: Win32Bridge.closeWindow,
          ),
        ],
      ),
    );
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
    return Container(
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
    );
  }
}

class _TopCircleButton extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final p = palette;
    final background = selected
        ? Colors.white
        : (idleBackground ?? Colors.transparent);
    final foreground = selected
        ? const Color(0xFF09090B)
        : (enabled ? p.textSecondary : p.textMuted);
    return Tooltip(
      message: tooltip,
      child: Opacity(
        opacity: enabled ? 1 : 0.5,
        child: InkWell(
          onTap: enabled ? onTap : null,
          customBorder: const CircleBorder(),
          hoverColor: p.isLight
              ? const Color(0x0F000000)
              : const Color(0x14FFFFFF),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: background,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: SpyIcon(icon, size: iconSize, color: foreground),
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
