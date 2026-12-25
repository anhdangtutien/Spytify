import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:spytify_ferrum/app_version.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/appearance_picker.dart';
import 'package:spytify_ferrum/widgets/auth_modal.dart';
import 'package:spytify_ferrum/widgets/avatar_crop_dialog.dart';
import 'package:spytify_ferrum/widgets/onboarding_modal.dart';
import 'package:spytify_ferrum/widgets/profile_media.dart';
import 'package:spytify_ferrum/widgets/recap_modal.dart';
import 'package:spytify_ferrum/widgets/settings_dialogs.dart';
import 'package:spytify_ferrum/widgets/shell_metrics.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_glass.dart';
import 'package:spytify_ferrum/widgets/spy_grain.dart';
import 'package:spytify_ferrum/widgets/spy_icon.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/track_row.dart';

const String _supportEmail = 'spytifycorp@gmail.com';
const String _repoUrl = 'https://github.com/anhdangtutien/Spytify';
const String _siteUrl = 'https://www.spytify.stream';

/// Các nhóm cài đặt. `keywords` viết không dấu, dùng cho ô tìm cài đặt.
enum _Category {
  appearance(
    Icons.palette_outlined,
    'Giao diện',
    'Appearance',
    'Nền, màu nhấn, bộ icon, độ mượt và ngôn ngữ.',
    'Theme, accent colour, icons, smoothness and language.',
    'icon bieu tuong pixel theme mau nhan accent nen den trang giang sinh christmas noel tuyet snow '
        'kinh glass dark light fps hieu nang do muot ngon ngu language english '
        'tieng viet',
  ),
  profile(
    Icons.person_outline_rounded,
    'Hồ sơ',
    'Profile',
    'Tên, ảnh và lời giới thiệu bạn bè nhìn thấy.',
    'The name, picture and bio your friends see.',
    'avatar anh dai dien anh bia banner ten hien thi tieu su bio display name',
  ),
  audio(
    Icons.graphic_eq_rounded,
    'Âm thanh',
    'Audio',
    'Âm lượng và cách chuyển bài.',
    'Volume and track transitions.',
    'phat nhac am luong volume crossfade chuyen bai playback',
  ),
  storage(
    Icons.download_rounded,
    'Tải xuống và sao lưu',
    'Downloads and backup',
    'Thư mục nhạc, đồng bộ đám mây và file sao lưu.',
    'Music folder, cloud sync and backup files.',
    'luu tru download storage thu muc folder offline dong bo dam may cloud '
        'json khoi phuc restore export xuat backup',
  ),
  account(
    Icons.shield_outlined,
    'Tài khoản và bảo mật',
    'Account and security',
    'Đăng nhập, mật khẩu và xác thực hai lớp.',
    'Sign-in, password and two-factor authentication.',
    'account username email dang nhap dang xuat google mat khau password 2fa '
        'totp xac thuc security thiet bi xoa tai khoan delete',
  ),
  system(
    Icons.computer_rounded,
    'Hệ thống',
    'System',
    'Khởi động, chạy ngầm, Discord và cập nhật.',
    'Startup, background mode, Discord and updates.',
    'cap nhat update phien ban version discord rich presence khay tray '
        'minimize khoi dong startup windows sua cai lai',
  ),
  history(
    Icons.history_rounded,
    'Lịch sử nghe',
    'Listening history',
    'Những gì bạn đã nghe trên Spytify.',
    'What you have played on Spytify.',
    'thong ke stats recap top artist nghe gan day nghe si',
  ),
  help(
    Icons.help_outline_rounded,
    'Trợ giúp',
    'Help',
    'Hướng dẫn, phím tắt và liên hệ.',
    'Guides, shortcuts and contact.',
    'ho tro lien he support contact ticket bao loi report github huong dan '
        'onboarding tour phim tat shortcut',
  );

  const _Category(
    this.icon,
    this.vi,
    this.en,
    this.noteVi,
    this.noteEn,
    this.keywords,
  );

  final IconData icon;
  final String vi;
  final String en;
  final String noteVi;
  final String noteEn;
  final String keywords;

  String label(String locale) => locale == 'en' ? en : vi;
  String note(String locale) => locale == 'en' ? noteEn : noteVi;

  bool matches(String query) {
    final needle = _withoutAccents(query.trim());
    return needle.isEmpty ||
        _withoutAccents('$vi $en $noteVi').contains(needle) ||
        keywords.contains(needle);
  }
}

String _withoutAccents(String input) {
  const groups = {
    'a': 'àáạảãâầấậẩẫăằắặẳẵ',
    'e': 'èéẹẻẽêềếệểễ',
    'i': 'ìíịỉĩ',
    'o': 'òóọỏõôồốộổỗơờớợởỡ',
    'u': 'ùúụủũưừứựửữ',
    'y': 'ỳýỵỷỹ',
    'd': 'đ',
  };
  var text = input.toLowerCase();
  for (final MapEntry(key: plain, value: accented) in groups.entries) {
    text = text.replaceAll(RegExp('[$accented]'), plain);
  }
  return text;
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.controller,
    this.compact = false,
  });

  final FerrumController controller;

  /// Bố cục điện thoại: danh sách nhóm trước, chạm vào mới mở từng nhóm.
  final bool compact;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  _Category? _opened;
  String _query = '';
  final _pages = GlobalKey<_AllCategoriesState>();

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    if (widget.compact) {
      final opened = _opened;
      return opened == null
          ? _menu(c, selected: null)
          : _CategoryPage(
              key: ValueKey(opened),
              controller: c,
              category: opened,
              onBack: () => setState(() => _opened = null),
            );
    }

    final selected = _opened ?? _Category.appearance;
    return Padding(
      padding: const EdgeInsets.only(top: 12, right: ShellMetrics.margin),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 288,
            child: SpyGlass(
              palette: c.palette,
              blurEnabled: !c.profile.lowPowerEffects,
              padding: const EdgeInsets.all(10),
              child: _menu(c, selected: selected),
            ),
          ),
          Expanded(
            child: KeyedSubtree(
              key: const ValueKey('settings-list'),
              child: _AllCategories(
                key: _pages,
                controller: c,
                onReached: (category) => setState(() => _opened = category),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _menu(FerrumController c, {required _Category? selected}) {
    final p = c.palette;
    final compact = widget.compact;
    final signedIn = c.authSession.authenticated;
    final categories = _Category.values.where((item) => item.matches(_query));

    final account = Padding(
      padding: const EdgeInsets.all(8),
      child: Row(
        children: [
          SpyProfileAvatar(controller: c, size: 48),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _displayName(c),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                Text(
                  signedIn ? 'Đã đăng nhập' : 'Chưa đăng nhập',
                  style: TextStyle(fontSize: 14, color: p.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    final search = TextField(
      onChanged: (value) => setState(() => _query = value),
      style: TextStyle(fontSize: 15, color: p.textPrimary),
      decoration: spyFieldDecoration(
        p,
        hint: 'Tìm cài đặt',
        prefix: Icon(Icons.search_rounded, color: p.textSecondary),
      ),
    );
    final session = SpyPillButton(
      palette: p,
      label: signedIn ? 'Đăng xuất' : 'Đăng nhập',
      primary: !signedIn,
      onTap: signedIn ? c.signOut : () => showAuthModal(context, c),
    );
    final rows = [
      for (final item in categories)
        _CategoryRow(
          palette: p,
          icon: item.icon,
          label: item.label(c.locale),
          selected: item == selected,
          showArrow: compact,
          onTap: () {
            setState(() => _opened = item);
            _pages.currentState?.scrollTo(item);
          },
        ),
      if (categories.isEmpty)
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            'Không có cài đặt nào khớp.',
            style: TextStyle(fontSize: 15, color: p.textSecondary),
          ),
        ),
    ];

    if (compact) {
      return ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Text(
            c.locale == 'en' ? 'Settings' : 'Cài đặt',
            style: spyDisplayStyle(p, size: 30),
          ),
          const SizedBox(height: 8),
          account,
          const SizedBox(height: 8),
          search,
          const SizedBox(height: 10),
          ...rows,
          const SizedBox(height: 16),
          session,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        account,
        const SizedBox(height: 6),
        search,
        const SizedBox(height: 10),
        Expanded(child: ListView(children: rows)),
        const SizedBox(height: 8),
        session,
      ],
    );
  }
}

String _displayName(FerrumController c) {
  final name = c.authSession.displayName.trim();
  return c.authSession.authenticated && name.isNotEmpty ? name : 'Khách';
}

void _notify(BuildContext context, String message) =>
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.palette,
    required this.icon,
    required this.label,
    required this.selected,
    required this.showArrow,
    required this.onTap,
  });

  final SpyPalette palette;
  final IconData icon;
  final String label;
  final bool selected;
  final bool showArrow;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final shape = BorderRadius.circular(18);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? p.textPrimary.withValues(alpha: 0.12)
            : Colors.transparent,
        borderRadius: shape,
        child: InkWell(
          onTap: onTap,
          borderRadius: shape,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Icon(icon, size: 22, color: p.textPrimary),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                ),
                if (showArrow)
                  Icon(Icons.chevron_right_rounded, color: p.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Mọi nhóm cài đặt nối tiếp trên một trang cuộn, dùng cho máy tính.
class _AllCategories extends StatefulWidget {
  const _AllCategories({
    super.key,
    required this.controller,
    required this.onReached,
  });

  final FerrumController controller;

  /// Người dùng cuộn tới nhóm khác.
  final ValueChanged<_Category> onReached;

  @override
  State<_AllCategories> createState() => _AllCategoriesState();
}

class _AllCategoriesState extends State<_AllCategories> {
  final ScrollController _scroll = ScrollController();
  final Map<_Category, GlobalKey> _keys = {
    for (final category in _Category.values) category: GlobalKey(),
  };

  /// Nhóm nằm ngoài màn hình dùng lại widget cũ, nên khi nhạc đang phát chỉ
  /// phần nhìn thấy phải dựng lại.
  final Map<_Category, Widget> _built = {};
  Object? _look;
  _Category _current = _Category.appearance;
  bool _jumping = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Khoảng trên và dưới của một nhóm, tính từ mép trên vùng cuộn.
  (double, double)? _span(_Category category) {
    final box = _keys[category]!.currentContext?.findRenderObject();
    final view = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || view is! RenderBox) return null;
    final top = box.localToGlobal(Offset.zero, ancestor: view).dy;
    return (top, top + box.size.height);
  }

  bool _isVisible(_Category category) {
    final span = _span(category);
    if (span == null) return true;
    final height = (context.findRenderObject()! as RenderBox).size.height;
    return span.$2 > -600 && span.$1 < height + 600;
  }

  void _onScroll() {
    setState(() {});
    if (_jumping) return;
    var reached = _Category.values.first;
    for (final category in _Category.values) {
      final span = _span(category);
      if (span != null && span.$1 <= 140) reached = category;
    }
    if (_scroll.position.extentAfter < 1) reached = _Category.values.last;
    if (reached == _current) return;
    _current = reached;
    widget.onReached(reached);
  }

  Future<void> scrollTo(_Category category) async {
    final span = _span(category);
    if (span == null || !_scroll.hasClients) return;
    _current = category;
    _jumping = true;
    final target = (_scroll.offset + span.$1 - 8).clamp(
      0.0,
      _scroll.position.maxScrollExtent,
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(target);
    } else {
      await _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
      );
    }
    _jumping = false;
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final look = (c.themeMode, c.accentPreset, c.locale);
    if (look != _look) {
      _look = look;
      _built.clear();
    }
    for (final category in _Category.values) {
      if (_built[category] == null || _isVisible(category)) {
        _built[category] = _CategoryContent(
          key: _keys[category],
          controller: c,
          category: category,
        );
      }
    }
    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        fit: StackFit.expand,
        children: [
          // Logo lấp phần trống bên phải, cửa sổ hẹp thì nhường chỗ.
          if (constraints.maxWidth >= 1000)
            Positioned(
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                child: SpyGrainLogo(
                  controller: c,
                  width: (constraints.maxWidth - 850).clamp(150, 340),
                ),
              ),
            ),
          SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(32, 8, 32, 24),
            child: Align(
              alignment: Alignment.topLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final category in _Category.values) ...[
                      if (category != _Category.values.first)
                        const SizedBox(height: 40),
                      _built[category]!,
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Một nhóm cài đặt trên điện thoại, có nút quay về danh sách nhóm.
class _CategoryPage extends StatelessWidget {
  const _CategoryPage({
    super.key,
    required this.controller,
    required this.category,
    required this.onBack,
  });

  final FerrumController controller;
  final _Category category;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        4,
        16,
        24 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        _CategoryContent(
          controller: controller,
          category: category,
          onBack: onBack,
        ),
      ],
    );
  }
}

/// Tiêu đề và các dòng cài đặt của một nhóm.
class _CategoryContent extends StatelessWidget {
  const _CategoryContent({
    super.key,
    required this.controller,
    required this.category,
    this.onBack,
  });

  final FerrumController controller;
  final _Category category;

  /// Chỉ có trên điện thoại.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final compact = onBack != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (compact) ...[
              IconButton(
                tooltip: 'Quay lại',
                onPressed: onBack,
                color: p.textPrimary,
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              const SizedBox(width: 4),
            ],
            Expanded(
              child: Text(
                category.label(c.locale),
                style: spyDisplayStyle(p, size: compact ? 28 : 40),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          category.note(c.locale),
          style: TextStyle(fontSize: 16, color: p.textSecondary),
        ),
        const SizedBox(height: 24),
        switch (category) {
          _Category.appearance => _AppearancePage(c),
          _Category.profile => _ProfilePage(c),
          _Category.audio => _AudioPage(c),
          _Category.storage => _StoragePage(c),
          _Category.account => _AccountPage(c),
          _Category.system => _SystemPage(c),
          _Category.history => _HistoryPage(c, compact: compact),
          _Category.help => _HelpPage(c),
        },
      ],
    );
  }
}

/// Nhóm các dòng cài đặt có chung một tiêu đề.
class _Group extends StatelessWidget {
  const _Group({
    required this.palette,
    required this.children,
    this.title,
    this.framed = true,
  });

  final SpyPalette palette;
  final String? title;
  final List<Widget> children;

  /// Tắt khi nội dung đã có khung riêng, như các ô chọn nền.
  final bool framed;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            Text(title!, style: spyDisplayStyle(p, size: 22)),
            const SizedBox(height: 12),
          ],
          if (!framed)
            ...children
          else
            DecoratedBox(
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (index, child) in children.indexed) ...[
                      if (index > 0)
                        Divider(
                          height: 1,
                          indent: 20,
                          endIndent: 20,
                          color: p.border,
                        ),
                      child,
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Một dòng cài đặt. Khi hẹp, các nút tự xuống dòng dưới phần chữ.
class _Setting extends StatelessWidget {
  const _Setting({
    required this.palette,
    required this.title,
    this.note,
    this.actions = const [],
  });

  final SpyPalette palette;
  final String title;
  final String? note;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
          ),
        ),
        if (note != null) ...[
          const SizedBox(height: 3),
          Text(
            note!,
            style: TextStyle(fontSize: 14, height: 1.4, color: p.textSecondary),
          ),
        ],
      ],
    );
    final buttons = Wrap(spacing: 8, runSpacing: 8, children: actions);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (actions.isEmpty) return text;
          if (constraints.maxWidth < 460 || actions.length > 2) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [text, const SizedBox(height: 12), buttons],
            );
          }
          return Row(
            children: [
              Expanded(child: text),
              const SizedBox(width: 16),
              buttons,
            ],
          );
        },
      ),
    );
  }
}

class _ToggleSetting extends StatelessWidget {
  const _ToggleSetting({
    required this.palette,
    required this.title,
    required this.note,
    required this.value,
    required this.onChanged,
  });

  final SpyPalette palette;
  final String title;
  final String note;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return SwitchListTile(
      value: value,
      onChanged: onChanged,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      activeThumbColor: p.onAccent,
      activeTrackColor: p.accent,
      inactiveThumbColor: p.textSecondary,
      inactiveTrackColor: p.surfaceElevated,
      title: Text(
        title,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: p.textPrimary,
        ),
      ),
      subtitle: Text(
        note,
        style: TextStyle(fontSize: 14, height: 1.4, color: p.textSecondary),
      ),
    );
  }
}

/// Dãy lựa chọn ngắn, chỉ một mục được chọn.
class _Segments<T> extends StatelessWidget {
  const _Segments({
    required this.palette,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final SpyPalette palette;
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Row(
        children: [
          for (final (id, label) in options)
            Expanded(
              child: Semantics(
                button: true,
                selected: id == value,
                child: Material(
                  color: id == value ? p.textPrimary : Colors.transparent,
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onChanged(id),
                    child: SizedBox(
                      height: 44,
                      child: Center(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: id == value ? p.canvas : p.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

SpyPillButton _button(
  SpyPalette p,
  String label,
  VoidCallback? onTap, {
  bool primary = false,
  bool busy = false,
}) => SpyPillButton(
  palette: p,
  label: label,
  height: 44,
  primary: primary,
  busy: busy,
  onTap: onTap,
);

class _AppearancePage extends StatelessWidget {
  const _AppearancePage(this.controller);

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final en = c.locale == 'en';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Group(
          palette: p,
          title: en ? 'Theme' : 'Nền',
          framed: false,
          children: [SpyAppearancePicker(controller: c)],
        ),
        if (p.isChristmas)
          _Group(
            palette: p,
            title: 'Tuyết rơi',
            children: [
              _ToggleSetting(
                palette: p,
                title: 'Hiệu ứng tuyết',
                note: 'Tuyết rơi khắp app khi dùng nền Giáng sinh.',
                value: c.snowEnabled,
                onChanged: c.setSnowEnabled,
              ),
              _ToggleSetting(
                palette: p,
                title: 'Tan tuyết',
                note: 'Tuyết đọng lại rồi tan dần.',
                value: c.snowMeltEnabled,
                onChanged: c.setSnowMeltEnabled,
              ),
            ],
          ),
        _Group(
          palette: p,
          title: en ? 'Smoothness' : 'Độ mượt',
          framed: false,
          children: [
            _Segments(
              palette: p,
              options: [
                ('high', en ? 'High' : 'Cao'),
                ('medium', en ? 'Medium' : 'Trung bình'),
                ('low', en ? 'Low' : 'Thấp'),
              ],
              value: c.profile.mode,
              onChanged: c.setPerformanceMode,
            ),
            const SizedBox(height: 10),
            Text(switch (c.profile.mode) {
              'high' => 'Tối đa 120 khung hình mỗi giây, đủ mọi hiệu ứng.',
              'medium' => 'Khoảng 90 khung hình mỗi giây, nhẹ hơn cho máy yếu.',
              _ =>
                'Khoảng 60 khung hình mỗi giây, tắt kính mờ và bớt hiệu ứng.',
            }, style: TextStyle(fontSize: 15, color: p.textSecondary)),
          ],
        ),
        _Group(
          palette: p,
          title: en ? 'Language' : 'Ngôn ngữ',
          framed: false,
          children: [
            _Segments(
              palette: p,
              options: const [('vi', 'Tiếng Việt'), ('en', 'English')],
              value: c.locale,
              onChanged: c.setLocale,
            ),
          ],
        ),
      ],
    );
  }
}

class _ProfilePage extends StatefulWidget {
  const _ProfilePage(this.controller);

  final FerrumController controller;

  @override
  State<_ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<_ProfilePage> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _bioCtrl;

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    _nameCtrl = TextEditingController(
      text: c.authSession.authenticated ? _displayName(c) : '',
    );
    _bioCtrl = TextEditingController(text: c.profileBio);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _bioCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    final c = widget.controller;
    final path = await Win32Bridge.pickImageFile();
    if (path == null || !mounted) return;
    final cropped = await showAvatarCropDialog(
      context,
      path,
      palette: c.palette,
    );
    if (cropped != null) c.setProfileAvatarPath(cropped);
  }

  Future<void> _pickBanner() async {
    final c = widget.controller;
    final path = await Win32Bridge.pickImageFile();
    if (path == null || !mounted) return;
    final cropped = await showAvatarCropDialog(
      context,
      path,
      palette: c.palette,
      title: 'Cắt ảnh bìa hồ sơ',
      aspectRatio: 3,
    );
    if (cropped != null) c.setProfileBannerPath(cropped);
  }

  void _save() {
    final c = widget.controller;
    final name = _nameCtrl.text.trim();
    final bio = _bioCtrl.text.trim();
    if (name.isNotEmpty) c.updateDisplayName(name);
    if (bio.isNotEmpty) unawaited(c.updateCloudProfile(bio: bio));
    _notify(context, 'Đã lưu hồ sơ.');
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final signedIn = c.authSession.authenticated;
    if (!signedIn) {
      return _Group(
        palette: p,
        children: [
          _Setting(
            palette: p,
            title: 'Đăng nhập để tạo hồ sơ',
            note: 'Tên, ảnh và lời giới thiệu được lưu theo tài khoản.',
            actions: [
              _button(
                p,
                'Đăng nhập',
                () => showAuthModal(context, c),
                primary: true,
              ),
            ],
          ),
        ],
      );
    }

    final banner = c.profileBannerPath;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: SizedBox(
            height: 190,
            child: hasProfileMedia(banner)
                ? buildProfileMediaImage(
                    banner!,
                    fallback: ColoredBox(color: p.surfaceElevated),
                  )
                : ColoredBox(color: p.surfaceElevated),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            SpyProfileAvatar(controller: c, size: 84),
            const SizedBox(width: 16),
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _button(p, 'Đổi ảnh đại diện', _pickAvatar),
                  _button(p, 'Đổi ảnh bìa', _pickBanner),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 26),
        _Group(
          palette: p,
          title: 'Hình có sẵn',
          framed: false,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (index, icon) in kSpyAvatarIcons.indexed)
                  IconButton(
                    tooltip: 'Hình số ${index + 1}',
                    isSelected: c.profileAvatarPreset == index,
                    onPressed: () => c.setProfileAvatarPreset(index),
                    style: IconButton.styleFrom(
                      fixedSize: const Size.square(56),
                      backgroundColor: p.surfaceElevated,
                      side: BorderSide(
                        color: c.profileAvatarPreset == index
                            ? p.accent
                            : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    icon: SpyIcon(icon, size: 26, color: p.textPrimary),
                  ),
              ],
            ),
          ],
        ),
        SpyField(
          palette: p,
          controller: _nameCtrl,
          label: 'Tên hiển thị',
          onSubmitted: (_) => _save(),
        ),
        const SizedBox(height: 18),
        SpyField(
          palette: p,
          controller: _bioCtrl,
          label: 'Giới thiệu',
          hint: 'Vài dòng về gu nhạc của bạn',
          maxLines: 3,
        ),
        const SizedBox(height: 18),
        Align(
          alignment: Alignment.centerLeft,
          child: _button(p, 'Lưu hồ sơ', _save, primary: true),
        ),
      ],
    );
  }
}

class _AudioPage extends StatelessWidget {
  const _AudioPage(this.controller);

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final volume = c.snapshot.volume.clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Group(
          palette: p,
          title: 'Âm lượng',
          framed: false,
          children: [
            Row(
              children: [
                Icon(Icons.volume_up_rounded, color: p.textPrimary),
                Expanded(
                  child: Slider(value: volume, onChanged: c.setVolume),
                ),
                SizedBox(
                  width: 52,
                  child: Text(
                    '${(volume * 100).round()}%',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 16, color: p.textPrimary),
                  ),
                ),
                const SizedBox(width: 12),
                _button(p, 'Về 80%', () => c.setVolume(0.8)),
              ],
            ),
          ],
        ),
        _Group(
          palette: p,
          title: 'Chuyển bài mượt',
          framed: false,
          children: [
            Text(
              'Bài sau nhỏ tiếng vào trong lúc bài trước nhỏ tiếng ra.',
              style: TextStyle(fontSize: 15, color: p.textSecondary),
            ),
            const SizedBox(height: 12),
            _Segments(
              palette: p,
              options: const [
                (0, 'Tắt'),
                (3, '3s'),
                (5, '5s'),
                (8, '8s'),
                (12, '12s'),
              ],
              value: c.crossfadeSecs,
              onChanged: c.setCrossfadeSecs,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Slider(
                    max: 12,
                    divisions: 12,
                    value: c.crossfadeSecs.clamp(0, 12).toDouble(),
                    onChanged: (value) => c.setCrossfadeSecs(value.round()),
                  ),
                ),
                SizedBox(
                  width: 72,
                  child: Text(
                    '${c.crossfadeSecs} giây',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 16, color: p.textPrimary),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

class _StoragePage extends StatelessWidget {
  const _StoragePage(this.controller);

  final FerrumController controller;

  Future<void> _pickFolder() async {
    final folder = await Win32Bridge.pickFolder();
    if (folder != null) await controller.scanLocalFolder(folder);
  }

  Future<void> _export(BuildContext context) async {
    final result = await controller.exportBackupJson();
    await Clipboard.setData(ClipboardData(text: result.json));
    if (!context.mounted) return;
    final content = '${result.albumCount} album (${result.trackCount} bài)';
    _notify(
      context,
      result.savedPath != null
          ? 'Đã lưu $content vào ${result.savedPath}.'
          : 'Đã sao chép $content vào bộ nhớ tạm.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final session = c.authSession;
    final folder = c.localFolderPath;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Group(
          palette: p,
          title: 'Nhạc trên máy',
          children: [
            _Setting(
              palette: p,
              title: 'Thư mục nhạc',
              note:
                  '${folder.isEmpty ? 'Downloads/Spytify' : folder}\n'
                  '${c.localTracks.length} bài',
              actions: [
                _button(p, 'Đổi thư mục', _pickFolder),
                _button(p, 'Xem nhạc', () => c.setLibraryTab(2)),
              ],
            ),
          ],
        ),
        _Group(
          palette: p,
          title: 'Đồng bộ đám mây',
          children: [
            _Setting(
              palette: p,
              title: session.authenticated
                  ? 'Đang bật cho ${session.email}'
                  : 'Chưa bật',
              note:
                  'Album, bài yêu thích và ảnh đại diện theo bạn qua máy khác.',
              actions: [
                session.authenticated
                    ? _button(
                        p,
                        'Đồng bộ ngay',
                        c.syncFavoritesToCloud,
                        primary: true,
                      )
                    : _button(
                        p,
                        'Đăng nhập',
                        () => showAuthModal(context, c),
                        primary: true,
                      ),
              ],
            ),
          ],
        ),
        _Group(
          palette: p,
          title: 'File sao lưu',
          children: [
            _Setting(
              palette: p,
              title: 'Xuất file sao lưu',
              note: 'Lưu album kèm link bài hát, bài yêu thích và cài đặt.',
              actions: [_button(p, 'Xuất file', () => _export(context))],
            ),
            _Setting(
              palette: p,
              title: 'Khôi phục từ file',
              note: 'Nhập lại album và bài hát từ file .json.',
              actions: [
                _button(
                  p,
                  'Khôi phục',
                  () => showRestoreBackupDialog(context, c),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

class _AccountPage extends StatelessWidget {
  const _AccountPage(this.controller);

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final session = c.authSession;
    void signIn() => showAuthModal(context, c);

    if (!session.authenticated) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Group(
            palette: p,
            children: [
              _Setting(
                palette: p,
                title: 'Bạn chưa đăng nhập',
                note:
                    'Đăng nhập để đồng bộ kho nhạc, tham gia Spy Jam và bảo vệ '
                    'tài khoản.',
                actions: [
                  _button(p, 'Đăng nhập / Đăng ký', signIn, primary: true),
                ],
              ),
            ],
          ),
          _TwoFactorGroup(c),
        ],
      );
    }

    final handle = _displayName(c).toLowerCase().replaceAll(RegExp(r'\s+'), '');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Group(
          palette: p,
          title: 'Tài khoản',
          children: [
            _Setting(
              palette: p,
              title: 'Tên đăng nhập',
              note:
                  '@$handle\nTên này cố định, muốn đổi thì gửi yêu cầu hỗ trợ.',
              actions: [
                _button(
                  p,
                  'Yêu cầu đổi',
                  () =>
                      showSupportTicketDialog(context, c, category: 'account'),
                ),
              ],
            ),
            _Setting(
              palette: p,
              title: 'Email',
              note: session.email,
              actions: [_button(p, 'Thay đổi', signIn)],
            ),
          ],
        ),
        _Group(
          palette: p,
          title: 'Bảo mật',
          children: [
            _Setting(
              palette: p,
              title: 'Mật khẩu',
              note: 'Nên dùng mật khẩu riêng cho Spytify.',
              actions: [
                _button(
                  p,
                  'Đổi mật khẩu',
                  () => showChangePasswordDialog(context, c),
                ),
              ],
            ),
            _Setting(
              palette: p,
              title: 'Thiết bị đang đăng nhập',
              note: 'Đăng xuất hết nếu bạn thấy có gì lạ.',
              actions: [
                _button(
                  p,
                  'Đăng xuất mọi thiết bị',
                  () => confirmLogoutAllDevices(context, c),
                ),
              ],
            ),
          ],
        ),
        _TwoFactorGroup(c),
        _Group(
          palette: p,
          title: 'Xóa tài khoản',
          children: [
            _Setting(
              palette: p,
              title: 'Xóa hồ sơ và dữ liệu trên đám mây',
              note: 'Đội hỗ trợ sẽ xử lý yêu cầu này. Không hoàn tác được.',
              actions: [
                SpyPillButton(
                  palette: p,
                  label: 'Xóa tài khoản',
                  danger: true,
                  height: 44,
                  onTap: () => showDeleteAccountDialog(context, c),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

class _TwoFactorGroup extends StatefulWidget {
  const _TwoFactorGroup(this.controller);

  final FerrumController controller;

  @override
  State<_TwoFactorGroup> createState() => _TwoFactorGroupState();
}

class _TwoFactorGroupState extends State<_TwoFactorGroup> {
  final TextEditingController _codeCtrl = TextEditingController();

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _disable() async {
    final error = await widget.controller.setTwoFactorCloud(enabled: false);
    if (mounted) _notify(context, error ?? 'Đã tắt xác thực hai lớp.');
  }

  Future<void> _verify() async {
    final c = widget.controller;
    final code = _codeCtrl.text.trim();
    await c.verifyTotp(code);
    if (c.totpVerified != true || !c.authSession.authenticated) return;
    final error = await c.setTwoFactorCloud(
      enabled: true,
      secret: c.totpSecret,
      code: code,
    );
    if (mounted) _notify(context, error ?? 'Đã bật xác thực hai lớp.');
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final enabled = c.twoFactorEnabled;
    final secret = c.totpSecret;
    return _Group(
      palette: p,
      title: 'Xác thực hai lớp',
      children: [
        _Setting(
          palette: p,
          title: enabled ? 'Đang bật' : 'Đang tắt',
          note:
              'Mỗi lần đăng nhập cần thêm mã 6 số từ Google Authenticator '
              'hoặc app tương tự.',
          actions: [
            enabled
                ? _button(p, 'Tắt', _disable)
                : _button(p, 'Bật xác thực hai lớp', c.generateTotp),
          ],
        ),
        if (secret != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SpyFieldLabel(
                  palette: p,
                  label: 'Nhập khóa này vào app xác thực',
                ),
                SelectableText(
                  secret,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: SpyField(
                        palette: p,
                        controller: _codeCtrl,
                        hint: 'Mã 6 số',
                        maxLength: 6,
                        keyboardType: TextInputType.number,
                        onSubmitted: (_) => _verify(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    _button(p, 'Xác nhận', _verify, primary: true),
                  ],
                ),
                if (c.totpVerified != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    c.totpVerified! ? 'Mã đúng.' : 'Mã chưa đúng, thử lại nhé.',
                    style: TextStyle(
                      fontSize: 14,
                      color: c.totpVerified! ? p.textPrimary : p.danger,
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _SystemPage extends StatelessWidget {
  const _SystemPage(this.controller);

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final update = c.updateInfo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Group(
          palette: p,
          title: 'Cập nhật',
          children: [
            _Setting(
              palette: p,
              title: 'Spytify $kSpytifyVersionLabel',
              note: switch (update?.hasUpdate) {
                true => 'Đã có bản mới trên GitHub.',
                false => 'Bạn đang dùng bản mới nhất.',
                null => 'Kiểm tra bản mới nhất trên GitHub.',
              },
              actions: [
                _button(
                  p,
                  'Kiểm tra bản mới',
                  () => c.checkForUpdate(),
                  busy: c.updateChecking,
                ),
                _button(
                  p,
                  'Sửa và cài lại',
                  c.updateChecking
                      ? null
                      : () => c.checkForUpdate(forceRepair: true),
                ),
              ],
            ),
          ],
        ),
        // iPhone không có khay hệ thống, khởi động cùng máy hay Discord.
        if (!Platform.isIOS)
          _Group(
            palette: p,
            title: 'Trên máy tính',
            children: [
              _ToggleSetting(
                palette: p,
                title: 'Khởi động cùng Windows',
                note: 'Tự mở Spytify khi bật máy.',
                value: c.launchAtStartup,
                onChanged: c.setLaunchAtStartup,
              ),
              _ToggleSetting(
                palette: p,
                title: 'Chạy ngầm ở khay hệ thống',
                note: 'Bấm nút đóng thì app ẩn xuống khay và nhạc vẫn phát.',
                value: c.minimizeToTray,
                onChanged: c.setMinimizeToTray,
              ),
              _ToggleSetting(
                palette: p,
                title: 'Hiện bài đang nghe trên Discord',
                note: 'Bạn bè trên Discord thấy bài bạn đang phát.',
                value: c.discordRpcEnabled,
                onChanged: (value) => c.setDiscordRpc(value, c.discordClientId),
              ),
            ],
          ),
      ],
    );
  }
}

class _HistoryPage extends StatefulWidget {
  const _HistoryPage(this.controller, {required this.compact});

  final FerrumController controller;
  final bool compact;

  @override
  State<_HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<_HistoryPage> {
  static const int _shortCount = 6;
  bool _showAll = false;

  String _topArtist() {
    final counts = <String, int>{};
    for (final track in widget.controller.history) {
      final artist = track.artist.trim();
      if (artist.isNotEmpty) counts[artist] = (counts[artist] ?? 0) + 1;
    }
    if (counts.isEmpty) return 'Chưa có';
    return counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final recent = c.history.take(_showAll ? 80 : _shortCount).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 36,
          runSpacing: 16,
          children: [
            for (final (label, value) in [
              ('Lượt nghe', '${c.history.length}'),
              ('Bài yêu thích', '${c.favorites.length}'),
              ('Nghe nhiều nhất', _topArtist()),
            ])
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: spyDisplayStyle(p, size: 32),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    style: TextStyle(fontSize: 14, color: p.textSecondary),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 20),
        Align(
          alignment: Alignment.centerLeft,
          child: SpyPillButton(
            palette: p,
            label: 'Xem Spytify Recap',
            icon: Icons.auto_awesome_rounded,
            primary: true,
            onTap: () => showRecapModal(context, c),
          ),
        ),
        const SizedBox(height: 26),
        Text('Vừa nghe', style: spyDisplayStyle(p, size: 22)),
        const SizedBox(height: 8),
        if (recent.isEmpty)
          Text(
            'Chưa có gì ở đây. Nghe một bài là bài đó sẽ hiện ra.',
            style: TextStyle(fontSize: 15, color: p.textSecondary),
          )
        else
          for (final (index, track) in recent.indexed)
            SpyTrackRow(
              controller: c,
              track: track,
              number: index + 1,
              compact: widget.compact,
              onPlay: () => c.playTrack(track),
            ),
        if (c.history.length > _shortCount) ...[
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: SpyPillButton(
              palette: p,
              label: _showAll
                  ? 'Thu gọn'
                  : 'Xem tất cả ${c.history.length} bài',
              onTap: () => setState(() => _showAll = !_showAll),
            ),
          ),
        ],
      ],
    );
  }
}

class _HelpPage extends StatelessWidget {
  const _HelpPage(this.controller);

  final FerrumController controller;

  void _copy(BuildContext context, String text, String message) {
    Clipboard.setData(ClipboardData(text: text));
    _notify(context, message);
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Group(
          palette: p,
          title: 'Hướng dẫn',
          children: [
            _Setting(
              palette: p,
              title: 'Làm quen với Spytify',
              note: 'Đi qua từng phần: tìm nhạc, album và Spy Jam.',
              actions: [
                _button(
                  p,
                  'Mở hướng dẫn',
                  () => showOnboardingModal(context, c),
                  primary: true,
                ),
              ],
            ),
            _Setting(
              palette: p,
              title: 'Phím tắt',
              note: 'Điều khiển nhạc bằng bàn phím.',
              actions: [
                _button(
                  p,
                  'Xem phím tắt',
                  () => showShortcutsDialog(context, p),
                ),
              ],
            ),
            _ToggleSetting(
              palette: p,
              title: 'Mở hướng dẫn sau khi cập nhật',
              note: 'Tự hiện khi vừa cài hoặc vừa lên bản mới.',
              value: c.showOnboardingOnInstallOrUpdate,
              onChanged: c.setShowOnboardingOnInstallOrUpdate,
            ),
          ],
        ),
        _Group(
          palette: p,
          title: 'Liên hệ',
          children: [
            _Setting(
              palette: p,
              title: 'Email hỗ trợ',
              note: _supportEmail,
              actions: [
                _button(
                  p,
                  'Sao chép',
                  () => _copy(context, _supportEmail, 'Đã sao chép email.'),
                ),
                _button(
                  p,
                  'Gửi yêu cầu',
                  () => showSupportTicketDialog(context, c),
                ),
              ],
            ),
            _Setting(
              palette: p,
              title: 'Trang web và mã nguồn',
              note: 'www.spytify.stream, làm bởi AnhDangTuTien.',
              actions: [
                _button(
                  p,
                  'Trang web',
                  () => Win32Bridge.openExternalUrl(_siteUrl),
                ),
                _button(
                  p,
                  'GitHub',
                  () => Win32Bridge.openExternalUrl(_repoUrl),
                ),
              ],
            ),
            _Setting(
              palette: p,
              title: 'Thông tin máy',
              note:
                  'Spytify $kSpytifyVersionLabel trên '
                  '${Platform.operatingSystem}. Gửi kèm khi báo lỗi.',
              actions: [
                _button(
                  p,
                  'Sao chép',
                  () => _copy(
                    context,
                    'Spytify $kSpytifyVersionLabel · '
                        '${Platform.operatingSystem} · '
                        'Rust ${c.rustReady ? 'ready' : 'preview'}',
                    'Đã sao chép thông tin máy.',
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
