
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/app_version.dart';
import 'package:spytify_ferrum/l10n/app_strings.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';

class SpySidebar extends StatelessWidget {
  const SpySidebar({
    super.key,
    required this.palette,
    required this.expanded,
    required this.activeSection,
    required this.onToggleExpand,
    required this.onSelect,
    this.locale = 'vi',
    this.favoritesCount = 0,
    this.albumsCount = 0,
    this.localCount = 0,
    this.libraryTab = 0,
    this.onSelectLibraryTab,
    this.onPickFolder,
    this.searchFilter = 'all',
    this.onSourceFilter,
    this.inVoiceCall = false,
    this.version = kSpytifyFerrumVersion,
    this.lowPowerEffects = false,
  });

  final SpyPalette palette;
  final bool expanded;
  final NavSection activeSection;
  final VoidCallback onToggleExpand;
  final ValueChanged<NavSection> onSelect;
  final String locale;
  final int favoritesCount;
  final int albumsCount;
  final int localCount;
  final int libraryTab;
  final ValueChanged<int>? onSelectLibraryTab;
  final VoidCallback? onPickFolder;
  final String searchFilter;
  final ValueChanged<String>? onSourceFilter;
  final bool inVoiceCall;
  final bool lowPowerEffects;
  final String version;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(locale);
    final width = expanded ? 224.0 : 64.0;
    final showExpanded = expanded;

    final sideBarBody = AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      width: width,
      decoration: BoxDecoration(
        color: palette.sidebarBg,
        border: Border(right: BorderSide(color: palette.border)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final expanded = showExpanded && constraints.maxWidth >= 150;
          return ClipRect(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _BrandHeader(
                  palette: palette,
                  expanded: expanded,
                  onToggleExpand: onToggleExpand,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  child: Column(
                    children: [
                      _NavItem(
                        palette: palette,
                        expanded: expanded,
                        icon: 'audio-lines',
                        label: s.homeNav,
                        selected: activeSection == NavSection.home,
                        onTap: () => onSelect(NavSection.home),
                      ),
                      const SizedBox(height: 2),
                      _NavItem(
                        palette: palette,
                        expanded: expanded,
                        icon: 'search',
                        label: s.search,
                        selected: activeSection == NavSection.search,
                        onTap: () => onSelect(NavSection.search),
                      ),
                      const SizedBox(height: 2),
                      _NavItem(
                        palette: palette,
                        expanded: expanded,
                        icon: 'spytify_mark',
                        label: s.spyjam,
                        selected: activeSection == NavSection.spyjam,
                        liveBadge: inVoiceCall,
                        groupBadge: true,
                        onTap: () => onSelect(NavSection.spyjam),
                      ),
                    ],
                  ),
                ),
                if (expanded)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            s.librarySection,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.9,
                              color: palette.textMuted,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 26,
                          height: 26,
                          child: IconButton(
                            tooltip: 'Chọn thư mục',
                            onPressed: onPickFolder,
                            padding: EdgeInsets.zero,
                            iconSize: 14,
                            color: palette.textMuted,
                            icon: Icon(
                              Icons.create_new_folder_outlined,
                              size: 15,
                              color: palette.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Divider(height: 1, color: palette.border),
                  ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Column(
                      children: [
                        _NavItem(
                          palette: palette,
                          expanded: expanded,
                          icon: 'layers',
                          label: s.myAlbums,
                          selected:
                              activeSection == NavSection.library &&
                              libraryTab == 3,
                          count: albumsCount,
                          onTap: () {
                            onSelectLibraryTab?.call(3);
                          },
                        ),
                        const SizedBox(height: 2),
                        _NavItem(
                          palette: palette,
                          expanded: expanded,
                          icon: 'hard-drive',
                          label: s.localMusic,
                          selected:
                              activeSection == NavSection.library &&
                              libraryTab == 2,
                          count: localCount,
                          onTap: () {
                            onSelectLibraryTab?.call(2);
                          },
                        ),
                        const SizedBox(height: 2),
                        _NavItem(
                          palette: palette,
                          expanded: expanded,
                          icon: 'spytify_mark',
                          label: s.catalog,
                          selected: activeSection == NavSection.catalog,
                          onTap: () => onSelect(NavSection.catalog),
                        ),
                        const SizedBox(height: 2),
                        _NavItem(
                          palette: palette,
                          expanded: expanded,
                          icon: 'youtube',
                          label: s.youTube,
                          selected:
                              activeSection == NavSection.library &&
                              libraryTab == 4,
                          onTap: () => onSelectLibraryTab?.call(4),
                        ),
                        const SizedBox(height: 2),
                        _NavItem(
                          palette: palette,
                          expanded: expanded,
                          icon: 'soundcloud',
                          label: s.soundCloud,
                          selected:
                              activeSection == NavSection.library &&
                              libraryTab == 5,
                          onTap: () => onSelectLibraryTab?.call(5),
                        ),
                        const SizedBox(height: 2),
                        _NavItem(
                          palette: palette,
                          expanded: expanded,
                          icon: 'audius',
                          label: s.audius,
                          selected:
                              activeSection == NavSection.library &&
                              libraryTab == 6,
                          onTap: () => onSelectLibraryTab?.call(6),
                        ),
                        const SizedBox(height: 2),
                        _NavItem(
                          palette: palette,
                          expanded: expanded,
                          icon: 'heart',
                          label: s.favorites,
                          selected:
                              activeSection == NavSection.library &&
                              libraryTab == 0,
                          count: favoritesCount,
                          onTap: () {
                            onSelectLibraryTab?.call(0);
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                Divider(height: 1, color: palette.border),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: expanded ? 14 : 4,
                    vertical: 8,
                  ),
                  child: expanded
                      ? Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Spytify Client',
                                style: TextStyle(
                                  fontSize: 10,

                                  color: palette.textMuted,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: palette.surfaceElevated.withValues(
                                  alpha: 0.55,
                                ),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: palette.borderStrong),
                              ),
                              child: Text(
                                'v$version',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: palette.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        )
                      : Center(
                          child: Text(
                            'v$version',
                            style: TextStyle(
                              fontSize: 8,
                              fontWeight: FontWeight.w700,

                              color: palette.textMuted,
                            ),
                          ),
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
    return SpyGlassBlur(
      enabled: palette.isGlass && !lowPowerEffects,
      child: sideBarBody,
    );
  }
}

class _BrandHeader extends StatefulWidget {
  const _BrandHeader({
    required this.palette,
    required this.expanded,
    required this.onToggleExpand,
  });

  final SpyPalette palette;
  final bool expanded;
  final VoidCallback onToggleExpand;

  @override
  State<_BrandHeader> createState() => _BrandHeaderState();
}

class _BrandHeaderState extends State<_BrandHeader> {
  bool _logoHovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final expanded = widget.expanded;
    final onToggleExpand = widget.onToggleExpand;
    final boxSize = expanded ? 36.0 : 40.0;
    final markSize = boxSize * 0.74;
    final logo = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _logoHovered = true),
      onExit: (_) => setState(() => _logoHovered = false),
      child: AnimatedScale(
        scale: _logoHovered ? 1.07 : 1.0,
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: boxSize,
          height: boxSize,
          decoration: BoxDecoration(
            color: palette.isLight
                ? palette.surfaceElevated
                : const Color(0xD914141E),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: palette.accent.withValues(
                alpha: _logoHovered ? 0.72 : 0.35,
              ),
            ),
            boxShadow: [
              BoxShadow(
                color: palette.accent.withValues(
                  alpha: _logoHovered ? 0.42 : 0.22,
                ),
                blurRadius: _logoHovered ? 18 : 14,
              ),
            ],
          ),
          alignment: Alignment.center,
          child: SpyIcon('spytify_mark', size: markSize, color: palette.accent),
        ),
      ),
    );

    if (!expanded) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: Tooltip(
            message: 'Mở rộng menu',
            child: InkWell(
              onTap: onToggleExpand,
              borderRadius: BorderRadius.circular(12),
              child: logo,
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 15, 10, 15),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: palette.border)),
      ),
      child: Row(
        children: [
          logo,
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        'Spytify',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: palette.textPrimary,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: palette.accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  'SPY MUSIC',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,

                    color: palette.textMuted,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Thu gọn menu',
            onPressed: onToggleExpand,
            constraints: const BoxConstraints(
              minWidth: 30,
              minHeight: 30,
              maxWidth: 32,
              maxHeight: 32,
            ),
            padding: EdgeInsets.zero,
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: Icon(
              Icons.keyboard_double_arrow_left_rounded,
              size: 17,
              color: palette.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatefulWidget {
  const _NavItem({
    required this.palette,
    required this.expanded,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
    this.liveBadge = false,
    this.groupBadge = false,
  });

  final SpyPalette palette;
  final bool expanded;
  final String icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int? count;
  final bool liveBadge;
  final bool groupBadge;

  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> {
  bool _hovered = false;

  Widget _buildNavIcon(String name, Color color) {
    if (name == 'spytify_mark' ||
        name == 'youtube' ||
        name == 'soundcloud' ||
        name == 'audius') {
      return SpyIcon(
        name,
        size: name == 'spytify_mark' ? 19 : 17,
        color: color,
      );
    }
    final IconData data = switch (name) {
      'audio-lines' => Icons.graphic_eq_rounded,
      'search' => Icons.search_rounded,
      'layers' => Icons.layers_rounded,
      'hard-drive' => Icons.storage_rounded,
      'heart' => Icons.favorite_border_rounded,
      'folder' => Icons.create_new_folder_outlined,
      _ => Icons.circle_outlined,
    };
    return Icon(data, size: 17, color: color);
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final expanded = widget.expanded;
    final selected = widget.selected;
    final hovered = _hovered;
    final activeOrHover = selected || hovered;

    final Gradient? bgGradient = selected
        ? LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              palette.accent.withValues(alpha: 0.22),
              palette.surfaceElevated.withValues(alpha: 0.88),
            ],
          )
        : (hovered
              ? LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    palette.accent.withValues(alpha: 0.14),
                    palette.surfaceElevated.withValues(
                      alpha: palette.isLight ? 0.85 : 0.62,
                    ),
                  ],
                )
              : null);

    final Color borderColor = selected
        ? palette.accent.withValues(alpha: 0.48)
        : (hovered
              ? palette.accent.withValues(alpha: 0.34)
              : Colors.transparent);

    final List<BoxShadow>? shadows = selected
        ? [
            BoxShadow(
              color: palette.accent.withValues(alpha: 0.18),
              blurRadius: 12,
            ),
          ]
        : (hovered
              ? [
                  BoxShadow(
                    color: palette.accent.withValues(alpha: 0.12),
                    blurRadius: 10,
                  ),
                ]
              : null);

    final content = AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOutCubic,
      height: 36,
      decoration: BoxDecoration(
        gradient: bgGradient,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
        boxShadow: shadows,
      ),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          Positioned(
            left: 0,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOutCubic,
              width: 3,
              height: selected ? 18 : (hovered ? 12 : 0),
              decoration: BoxDecoration(
                color: palette.accent,
                borderRadius: BorderRadius.circular(99),
                boxShadow: activeOrHover
                    ? [
                        BoxShadow(
                          color: palette.accent.withValues(alpha: 0.6),
                          blurRadius: 6,
                        ),
                      ]
                    : null,
              ),
            ),
          ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOutCubic,
            transform: Matrix4.translationValues(
              expanded && hovered && !selected ? 2.5 : 0.0,
              0.0,
              0.0,
            ),
            padding: EdgeInsets.symmetric(horizontal: expanded ? 12 : 0),
            child: Row(
              mainAxisAlignment: expanded
                  ? MainAxisAlignment.start
                  : MainAxisAlignment.center,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AnimatedScale(
                      scale: activeOrHover ? 1.10 : 1.0,
                      duration: const Duration(milliseconds: 150),
                      curve: Curves.easeOutCubic,
                      child: _buildNavIcon(
                        widget.icon,
                        activeOrHover ? palette.accent : palette.textMuted,
                      ),
                    ),
                    if (widget.groupBadge)
                      Positioned(
                        right: -5,
                        bottom: -2,
                        child: CustomPaint(
                          size: const Size(12, 8),
                          painter: _MiniGroupBadgePainter(
                            color: activeOrHover
                                ? palette.accent
                                : palette.textSecondary,
                            cutoutColor: selected
                                ? Color.alphaBlend(
                                    palette.accent.withValues(alpha: 0.20),
                                    palette.sidebarBg,
                                  )
                                : palette.sidebarBg,
                          ),
                        ),
                      ),
                    if (!expanded && widget.liveBadge)
                      Positioned(
                        right: -3,
                        top: -2,
                        child: Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: palette.success,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: palette.sidebarBg,
                              width: 1.2,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                if (expanded) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w400,
                        color: activeOrHover
                            ? palette.textPrimary
                            : palette.textSecondary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (widget.liveBadge)
                    Container(
                      margin: const EdgeInsets.only(left: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: palette.success.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: palette.success.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        'LIVE',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: palette.success,
                        ),
                      ),
                    )
                  else if (widget.count != null && widget.count! > 0)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Text(
                        '${widget.count}',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w400,
                          color: activeOrHover
                              ? palette.accent
                              : palette.textMuted,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );

    return Tooltip(
      message: expanded ? '' : widget.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: content,
        ),
      ),
    );
  }
}

class _MiniGroupBadgePainter extends CustomPainter {
  const _MiniGroupBadgePainter({
    required this.color,
    required this.cutoutColor,
  });

  final Color color;
  final Color cutoutColor;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 12.0;
    final sy = size.height / 8.0;

    final cutout = Paint()
      ..color = cutoutColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    void drawPerson(double cx, double headY, double headR, double bodyTopY, double bodyHalfW, double bottomY) {
      final path = Path()
        ..addOval(Rect.fromCircle(center: Offset(cx * sx, headY * sy), radius: headR * sx))
        ..addRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTRB((cx - bodyHalfW) * sx, bodyTopY * sy, (cx + bodyHalfW) * sx, bottomY * sy),
            topLeft: Radius.circular(bodyHalfW * sx),
            topRight: Radius.circular(bodyHalfW * sx),
          ),
        );
      canvas.drawPath(path, cutout);
      canvas.drawPath(path, fill);
    }

    // Back side figures
    drawPerson(2.2, 2.9, 1.15, 4.7, 1.75, 7.6);
    drawPerson(9.8, 2.9, 1.15, 4.7, 1.75, 7.6);
    // Front center figure
    drawPerson(6.0, 2.1, 1.45, 4.1, 2.35, 7.8);
  }

  @override
  bool shouldRepaint(covariant _MiniGroupBadgePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.cutoutColor != cutoutColor;
}
