import 'package:spytify_ferrum/theme/ref_art.dart';
import 'package:spytify_ferrum/widgets/cover_image.dart';

import 'dart:async';
import 'dart:io';

import 'package:spytify_ferrum/l10n/tr.dart';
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
import 'package:spytify_ferrum/widgets/qr_code_view.dart';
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
  profile(
    Icons.person_outline_rounded,
    'Hồ sơ',
    'Profile',
    'Tên, ảnh và lời giới thiệu bạn bè nhìn thấy.',
    'The name, picture and bio your friends see.',
    'avatar anh dai dien anh bia banner ten hien thi tieu su bio display name',
  ),
  appearance(
    Icons.palette_outlined,
    'Giao diện',
    'Appearance',
    'Nền, màu nhấn, bộ icon, độ mượt và ngôn ngữ.',
    'Theme, accent colour, icons, smoothness and language.',
    'icon bieu tuong pixel theme mau nhan accent nen den trang giang sinh christmas noel tuyet snow '
        'tet nguyen dan lunar new year hoa mai dao canh hoa petal '
        'kinh glass dark light fps hieu nang do muot ngon ngu language english '
        'tieng viet',
  ),
  audio(
    Icons.graphic_eq_rounded,
    'Âm thanh',
    'Audio',
    'Âm lượng và cách chuyển bài.',
    'Volume and track transitions.',
    'phat nhac am luong volume crossfade chuyen bai playback ung dung khac nen mix other apps game',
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
    'Đăng nhập, gói Premium, giftcode và bảo mật.',
    'Sign-in, Premium, gift codes and security.',
    'account username email dang nhap dang xuat google mat khau password 2fa '
        'totp xac thuc security thiet bi xoa tai khoan delete '
        'premium goi giftcode gift code nhap ma qua tang redeem',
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

    final selected = _opened ?? _Category.values.first;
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
                  signedIn
                      ? tr('Đã đăng nhập', 'Signed in')
                      : tr('Chưa đăng nhập', 'Not signed in'),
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
        hint: tr('Tìm cài đặt', 'Search settings'),
        prefix: Icon(Icons.search_rounded, color: p.textSecondary),
      ),
    );
    final session = SpyPillButton(
      palette: p,
      label: signedIn
          ? tr('Đăng xuất', 'Sign out')
          : tr('Đăng nhập', 'Sign in'),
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
            tr('Không có cài đặt nào khớp.', 'No matching settings.'),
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
        Expanded(
          child: ListView(padding: EdgeInsets.zero, children: rows),
        ),
        const SizedBox(height: 8),
        session,
      ],
    );
  }
}

String _displayName(FerrumController c) {
  final name = c.authSession.displayName.trim();
  return c.authSession.authenticated && name.isNotEmpty
      ? name
      : tr('Khách', 'Guest');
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
  _Category _current = _Category.values.first;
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
            padding: EdgeInsets.fromLTRB(
              32,
              8,
              32,
              24 + MediaQuery.paddingOf(context).bottom,
            ),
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
                tooltip: tr('Quay lại', 'Back'),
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
          title: en ? 'Theme' : tr('Nền', 'Background'),
          framed: false,
          children: [SpyAppearancePicker(controller: c)],
        ),
        if (p.isChristmas)
          _Group(
            palette: p,
            title: tr('Tuyết rơi', 'Snowfall'),
            children: [
              _ToggleSetting(
                palette: p,
                title: tr('Hiệu ứng tuyết', 'Snow effect'),
                note: tr(
                  'Tuyết rơi khắp app khi dùng nền Giáng sinh.',
                  'Snow falls across the app with the Christmas background.',
                ),
                value: c.snowEnabled,
                onChanged: c.setSnowEnabled,
              ),
              _ToggleSetting(
                palette: p,
                title: tr('Tan tuyết', 'Melting snow'),
                note: tr(
                  'Tuyết đọng lại rồi tan dần.',
                  'Snow settles, then slowly melts.',
                ),
                value: c.snowMeltEnabled,
                onChanged: c.setSnowMeltEnabled,
              ),
            ],
          ),
        if (p.isLunar)
          // Dùng chung hai lựa chọn đã lưu với tuyết: hiệu ứng rơi và phản ứng
          // với con trỏ.
          _Group(
            palette: p,
            title: tr('Cánh hoa rơi', 'Falling petals'),
            children: [
              _ToggleSetting(
                palette: p,
                title: tr('Hiệu ứng cánh hoa', 'Petal effect'),
                note: tr(
                  'Hoa mai hoặc hoa đào rơi khắp app khi dùng nền Tết.',
                  'Blossom petals fall across the app with the Lunar New Year background.',
                ),
                value: c.snowEnabled,
                onChanged: c.setSnowEnabled,
              ),
              _ToggleSetting(
                palette: p,
                title: tr('Quét cánh hoa', 'Sweep petals'),
                note: tr(
                  'Rê chuột qua mép dưới để hất cánh hoa bay lên.',
                  'Move the pointer along the bottom edge to scatter petals.',
                ),
                value: c.snowMeltEnabled,
                onChanged: c.setSnowMeltEnabled,
              ),
            ],
          ),
        _Group(
          palette: p,
          title: en ? 'Smoothness' : tr('Độ mượt', 'Smoothness'),
          framed: false,
          children: [
            SpySegments(
              palette: p,
              options: [
                ('high', en ? 'High' : 'Cao'),
                ('medium', en ? 'Medium' : tr('Trung bình', 'Medium')),
                ('low', en ? 'Low' : tr('Thấp', 'Low')),
              ],
              value: c.profile.mode,
              onChanged: c.setPerformanceMode,
            ),
            const SizedBox(height: 10),
            Text(switch (c.profile.mode) {
              'high' => tr(
                'Tối đa 120 khung hình mỗi giây, đủ mọi hiệu ứng.',
                'Up to 120 frames per second with every effect.',
              ),
              'medium' => tr(
                'Khoảng 90 khung hình mỗi giây, nhẹ hơn cho máy yếu.',
                'About 90 frames per second, lighter on slower computers.',
              ),
              _ => tr(
                'Khoảng 60 khung hình mỗi giây, tắt kính mờ và bớt hiệu ứng.',
                'About 60 frames per second, no glass blur and fewer effects.',
              ),
            }, style: TextStyle(fontSize: 15, color: p.textSecondary)),
          ],
        ),
        _Group(
          palette: p,
          title: en ? 'Language' : tr('Ngôn ngữ', 'Language'),
          framed: false,
          children: [
            SpySegments(
              palette: p,
              options: const [('en', 'English'), ('vi', 'Tiếng Việt')],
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
      title: tr('Cắt ảnh bìa hồ sơ', 'Crop profile cover'),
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
    _notify(context, tr('Đã lưu hồ sơ.', 'Profile saved.'));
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
            title: tr('Đăng nhập để tạo hồ sơ', 'Sign in to create a profile'),
            note: tr(
              'Tên, ảnh và lời giới thiệu được lưu theo tài khoản.',
              'Your name, picture and bio are saved to your account.',
            ),
            actions: [
              _button(
                p,
                tr('Đăng nhập', 'Sign in'),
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
                  _button(
                    p,
                    tr('Đổi ảnh đại diện', 'Change picture'),
                    _pickAvatar,
                  ),
                  _button(p, tr('Đổi ảnh bìa', 'Change cover'), _pickBanner),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 26),
        _Group(
          palette: p,
          title: tr('Hình có sẵn', 'Built-in pictures'),
          framed: false,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (index, icon) in kSpyAvatarIcons.indexed)
                  IconButton(
                    tooltip: tr('Hình số ${index + 1}', 'Picture ${index + 1}'),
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
          label: tr('Tên hiển thị', 'Display name'),
          onSubmitted: (_) => _save(),
        ),
        const SizedBox(height: 18),
        SpyField(
          palette: p,
          controller: _bioCtrl,
          label: tr('Giới thiệu', 'About'),
          hint: tr(
            'Vài dòng về gu nhạc của bạn',
            'A few lines about your music taste',
          ),
          maxLines: 3,
        ),
        const SizedBox(height: 18),
        Align(
          alignment: Alignment.centerLeft,
          child: _button(
            p,
            tr('Lưu hồ sơ', 'Save profile'),
            _save,
            primary: true,
          ),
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
          title: tr('Âm lượng', 'Volume'),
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
                _button(p, tr('Về 80%', 'Set to 80%'), () => c.setVolume(0.8)),
              ],
            ),
          ],
        ),
        _Group(
          palette: p,
          title: tr('Chuyển bài mượt', 'Crossfade'),
          framed: false,
          children: [
            Text(
              tr(
                'Bài sau nhỏ tiếng vào trong lúc bài trước nhỏ tiếng ra.',
                'The next song fades in while the last one fades out.',
              ),
              style: TextStyle(fontSize: 15, color: p.textSecondary),
            ),
            const SizedBox(height: 12),
            SpySegments(
              palette: p,
              options: [
                (0, tr('Tắt', 'Off')),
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
                    tr('${c.crossfadeSecs} giây', '${c.crossfadeSecs} s'),
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 16, color: p.textPrimary),
                  ),
                ),
              ],
            ),
          ],
        ),
        if (Platform.isIOS ||
            Platform.isAndroid ||
            MediaQuery.sizeOf(context).width < 760)
          _MixWithAppsCard(controller: c),
      ],
    );
  }
}

/// Phát cùng app khác, kèm ba ví dụ để thấy ngay nhạc chạy hay dừng lúc nào.
class _MixWithAppsCard extends StatelessWidget {
  const _MixWithAppsCard({required this.controller});

  final FerrumController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.palette;
    final on = c.mixWithOtherApps;
    final snap = c.snapshot;

    Widget row({
      required Widget leading,
      required String title,
      required String note,
      required IconData state,
      bool accent = false,
    }) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox.square(dimension: 46, child: leading),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  note,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: p.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Icon(state, size: 22, color: accent ? p.accent : p.textPrimary),
        ],
      ),
    );

    Widget tile(IconData icon) => ColoredBox(
      color: p.textPrimary.withValues(alpha: 0.16),
      child: Icon(icon, size: 22, color: p.textPrimary),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 26),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 18, 14, 14),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: p.borderStrong),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MergeSemantics(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Phát cùng app khác', 'Play with other apps'),
                          style: spyDisplayStyle(p, size: 22),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          tr(
                            'Nhạc không dừng khi bạn mở game hay lướt web.',
                            'Music keeps going while you play games or browse.',
                          ),
                          style: TextStyle(
                            fontSize: 15,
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
                    onChanged: c.setMixWithOtherApps,
                    activeThumbColor: p.onAccent,
                    activeTrackColor: p.accent,
                    inactiveThumbColor: p.textSecondary,
                    inactiveTrackColor: p.surfaceElevated,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 7),
              decoration: BoxDecoration(
                color: p.surfaceElevated,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                children: [
                  row(
                    leading: ColoredBox(
                      color: p.surface,
                      child: snap.hasTrack
                          ? SpyCoverImage(
                              url: snap.coverArt,
                              assetPath: refArtFor(snap.title),
                              fit: BoxFit.cover,
                              fallback: tile(Icons.music_note_rounded),
                            )
                          : tile(Icons.music_note_rounded),
                    ),
                    title: 'Spytify',
                    note: snap.hasTrack
                        ? tr('Đang phát ${snap.title}', 'Playing ${snap.title}')
                        : tr('Nhạc của bạn', 'Your music'),
                    state: Icons.graphic_eq_rounded,
                    accent: true,
                  ),
                  row(
                    leading: tile(Icons.movie_rounded),
                    title: tr('Video, game', 'Videos, games'),
                    note: on && c.duckWithOtherApps
                        ? tr('Spytify tự nhỏ tiếng', 'Spytify turns down')
                        : on
                        ? tr('Phát tiếng cùng lúc', 'Plays at the same time')
                        : tr('Nhạc tạm dừng', 'Music pauses'),
                    state: on ? Icons.volume_up_rounded : Icons.pause_rounded,
                  ),
                  row(
                    leading: tile(Icons.call_rounded),
                    title: tr('Cuộc gọi', 'Phone calls'),
                    note: tr(
                      'Nhạc vẫn dừng khi có cuộc gọi',
                      'Music still pauses for calls',
                    ),
                    state: Icons.pause_rounded,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            MergeSemantics(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Tự nhỏ tiếng', 'Turn down automatically'),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tr(
                            'Hạ còn khoảng 25% khi app khác có tiếng, xong thì tăng lại.',
                            'Drops to about 25% while another app plays, then comes back.',
                          ),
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
                    value: c.duckWithOtherApps,
                    onChanged: c.setDuckWithOtherApps,
                    activeThumbColor: p.onAccent,
                    activeTrackColor: p.accent,
                    inactiveThumbColor: p.textSecondary,
                    inactiveTrackColor: p.surfaceElevated,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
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
    final content = tr(
      '${result.albumCount} album (${result.trackCount} bài)',
      '${result.albumCount} albums (${result.trackCount} songs)',
    );
    _notify(
      context,
      result.savedPath != null
          ? tr(
              'Đã lưu $content vào ${result.savedPath}.',
              'Saved $content to ${result.savedPath}.',
            )
          : tr(
              'Đã sao chép $content vào bộ nhớ tạm.',
              'Copied $content to the clipboard.',
            ),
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
          title: tr('Nhạc trên máy', 'Local music'),
          children: [
            _Setting(
              palette: p,
              title: tr('Thư mục nhạc', 'Music folder'),
              note: tr(
                '${folder.isEmpty ? 'Downloads/Spytify' : folder}\n'
                    '${c.localTracks.length} bài',
                '${folder.isEmpty ? 'Downloads/Spytify' : folder}\n${c.localTracks.length} songs',
              ),
              actions: [
                _button(p, tr('Đổi thư mục', 'Change folder'), _pickFolder),
                _button(
                  p,
                  tr('Xem nhạc', 'View music'),
                  () => c.setLibraryTab(2),
                ),
              ],
            ),
          ],
        ),
        _Group(
          palette: p,
          title: tr('Đồng bộ đám mây', 'Cloud sync'),
          children: [
            _Setting(
              palette: p,
              title: session.authenticated
                  ? tr(
                      'Đang bật cho ${session.email}',
                      'On for ${session.email}',
                    )
                  : tr('Chưa bật', 'Off'),
              note: tr(
                'Album, bài yêu thích và ảnh đại diện theo bạn qua máy khác.',
                'Albums, liked songs and your picture follow you to other devices.',
              ),
              actions: [
                session.authenticated
                    ? _button(
                        p,
                        tr('Đồng bộ ngay', 'Sync now'),
                        c.syncFavoritesToCloud,
                        primary: true,
                      )
                    : _button(
                        p,
                        tr('Đăng nhập', 'Sign in'),
                        () => showAuthModal(context, c),
                        primary: true,
                      ),
              ],
            ),
          ],
        ),
        _Group(
          palette: p,
          title: tr('File sao lưu', 'Backup file'),
          children: [
            _Setting(
              palette: p,
              title: tr('Xuất file sao lưu', 'Export a backup'),
              note: tr(
                'Lưu album kèm link bài hát, bài yêu thích và cài đặt.',
                'Saves albums with song links, liked songs and settings.',
              ),
              actions: [
                _button(p, tr('Xuất file', 'Export'), () => _export(context)),
              ],
            ),
            _Setting(
              palette: p,
              title: tr('Khôi phục từ file', 'Restore from a file'),
              note: tr(
                'Nhập lại album và bài hát từ file .json.',
                'Bring back albums and songs from a .json file.',
              ),
              actions: [
                _button(
                  p,
                  tr('Khôi phục', 'Restore'),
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
                title: tr('Bạn chưa đăng nhập', 'You are not signed in'),
                note: tr(
                  'Đăng nhập để đồng bộ kho nhạc, tham gia Spy Jam, nhập '
                      'giftcode và bảo vệ tài khoản.',
                  'Sign in to sync your library, join Spy Jam, use a gift code and protect your account.',
                ),
                actions: [
                  _button(
                    p,
                    tr('Đăng nhập / Đăng ký', 'Sign in / Sign up'),
                    signIn,
                    primary: true,
                  ),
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
          title: tr('Tài khoản', 'Account'),
          children: [
            _Setting(
              palette: p,
              title: tr('Tên đăng nhập', 'Username'),
              note: tr(
                '@$handle\nTên này cố định, muốn đổi thì gửi yêu cầu hỗ trợ.',
                '@$handle\nThis name is fixed. To change it, send a support request.',
              ),
              actions: [
                _button(
                  p,
                  tr('Yêu cầu đổi', 'Request change'),
                  () =>
                      showSupportTicketDialog(context, c, category: 'account'),
                ),
              ],
            ),
            _Setting(
              palette: p,
              title: 'Email',
              note: session.email,
              actions: [_button(p, tr('Thay đổi', 'Change'), signIn)],
            ),
          ],
        ),
        _PremiumGroup(c, key: ValueKey(session.userId)),
        _Group(
          palette: p,
          title: tr('Bảo mật', 'Security'),
          children: [
            _Setting(
              palette: p,
              title: tr('Mật khẩu', 'Password'),
              note: tr(
                'Nên dùng mật khẩu riêng cho Spytify.',
                'Use a password only for Spytify.',
              ),
              actions: [
                _button(
                  p,
                  tr('Đổi mật khẩu', 'Change password'),
                  () => showChangePasswordDialog(context, c),
                ),
              ],
            ),
            _Setting(
              palette: p,
              title: tr('Thiết bị đang đăng nhập', 'Signed-in devices'),
              note: tr(
                'Đăng xuất hết nếu bạn thấy có gì lạ.',
                'Sign out everywhere if something looks wrong.',
              ),
              actions: [
                _button(
                  p,
                  tr('Đăng xuất mọi thiết bị', 'Sign out all devices'),
                  () => confirmLogoutAllDevices(context, c),
                ),
              ],
            ),
          ],
        ),
        _TwoFactorGroup(c),
        _Group(
          palette: p,
          title: tr('Xóa tài khoản', 'Delete account'),
          children: [
            _Setting(
              palette: p,
              title: tr(
                'Xóa hồ sơ và dữ liệu trên đám mây',
                'Delete your profile and cloud data',
              ),
              note: tr(
                'Đội hỗ trợ sẽ xử lý yêu cầu này. Không hoàn tác được.',
                "The support team handles this request. It can't be undone.",
              ),
              actions: [
                SpyPillButton(
                  palette: p,
                  label: tr('Xóa tài khoản', 'Delete account'),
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

/// Gói đang dùng và ô nhập giftcode.
class _PremiumGroup extends StatefulWidget {
  const _PremiumGroup(this.controller, {super.key});

  final FerrumController controller;

  @override
  State<_PremiumGroup> createState() => _PremiumGroupState();
}

class _PremiumGroupState extends State<_PremiumGroup> {
  final TextEditingController _codeCtrl = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Admin có thể vừa cấp gói trong lúc app đang mở.
    unawaited(widget.controller.refreshEntitlements());
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _redeem() async {
    if (_sending) return;
    if (_codeCtrl.text.trim().isEmpty) {
      setState(() => _error = tr('Nhập mã trước đã.', 'Enter a code first.'));
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final error = await widget.controller.redeemGiftCode(_codeCtrl.text);
    if (!mounted) return;
    setState(() {
      _sending = false;
      _error = error;
      if (error == null) _codeCtrl.clear();
    });
    if (error == null) {
      _notify(
        context,
        tr('Đã đổi mã. Premium đang bật.', 'Code accepted. Premium is on.'),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final plan = c.plan;
    final until = plan?.until?.toLocal();
    return _Group(
      palette: p,
      title: tr('Gói Premium', 'Premium plan'),
      children: [
        _Setting(
          palette: p,
          title: switch (plan) {
            null => tr('Chưa xem được gói', "Couldn't load your plan"),
            (premium: true, until: _) => tr(
              'Đang dùng Premium',
              'You have Premium',
            ),
            _ => tr('Đang dùng gói Free', "You're on Free"),
          },
          note: switch (plan) {
            null => tr(
              'Kiểm tra mạng rồi mở lại trang này.',
              'Check your connection and open this page again.',
            ),
            (premium: true, until: _) when until == null => tr(
              'Vĩnh viễn, không cần gia hạn.',
              'For life, nothing to renew.',
            ),
            (premium: true, until: _) => tr(
              'Đến ${until!.hour.toString().padLeft(2, '0')}:'
                  '${until.minute.toString().padLeft(2, '0')} ngày '
                  '${until.day}/${until.month}/${until.year}.',
              'Until ${until.year}-${until.month.toString().padLeft(2, '0')}-'
                  '${until.day.toString().padLeft(2, '0')} '
                  '${until.hour.toString().padLeft(2, '0')}:'
                  '${until.minute.toString().padLeft(2, '0')}.',
            ),
            _ => tr(
              'Premium có thêm token Vesper và chia sẻ màn hình 1080p.',
              'Premium adds more Vesper tokens and 1080p screen sharing.',
            ),
          },
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SpyFieldLabel(palette: p, label: 'Giftcode'),
              LayoutBuilder(
                builder: (context, box) {
                  final field = SpyField(
                    palette: p,
                    controller: _codeCtrl,
                    hint: 'SPY-XXXX-XXXX-XXXX',
                    enabled: !_sending,
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                    onSubmitted: (_) => _redeem(),
                  );
                  final button = _button(
                    p,
                    tr('Đổi mã', 'Redeem'),
                    _redeem,
                    primary: true,
                    busy: _sending,
                  );
                  // Mã dài 18 ký tự, đứng chung hàng với nút trên điện thoại thì bị che.
                  if (box.maxWidth < 380) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [field, const SizedBox(height: 10), button],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: field),
                      const SizedBox(width: 10),
                      button,
                    ],
                  );
                },
              ),
              if (_error case final error?) ...[
                const SizedBox(height: 10),
                Text(error, style: TextStyle(fontSize: 14, color: p.danger)),
              ],
            ],
          ),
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
  bool _disabling = false;
  bool _sending = false;

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  void _toggleDisabling() {
    _codeCtrl.clear();
    setState(() => _disabling = !_disabling);
  }

  /// Máy chủ đòi mã hiện tại, để phiên bị lộ không tự tắt được lớp bảo vệ này.
  Future<void> _disable() async {
    if (_sending) return;
    final code = _codeCtrl.text.trim();
    if (code.length != 6) {
      _notify(
        context,
        tr('Nhập đủ 6 số trong app xác thực.', 'Enter all 6 digits.'),
      );
      return;
    }
    setState(() => _sending = true);
    final error = await widget.controller.setTwoFactorCloud(
      enabled: false,
      code: code,
    );
    if (!mounted) return;
    _codeCtrl.clear();
    setState(() {
      _sending = false;
      if (error == null) _disabling = false;
    });
    _notify(
      context,
      error ?? tr('Đã tắt xác thực hai lớp.', 'Two-step verification is off.'),
    );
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
    if (mounted) {
      if (error == null) _codeCtrl.clear();
      _notify(
        context,
        error ?? tr('Đã bật xác thực hai lớp.', 'Two-step verification is on.'),
      );
    }
  }

  Widget _codeRow(SpyPalette p, VoidCallback onSubmit, {bool busy = false}) =>
      Row(
        children: [
          Expanded(
            child: SpyField(
              palette: p,
              controller: _codeCtrl,
              hint: tr('Mã 6 số', '6-digit code'),
              maxLength: 6,
              keyboardType: TextInputType.number,
              onSubmitted: (_) => onSubmit(),
            ),
          ),
          const SizedBox(width: 10),
          _button(
            p,
            tr('Xác nhận', 'Confirm'),
            onSubmit,
            primary: true,
            busy: busy,
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final enabled = c.twoFactorEnabled;
    final secret = c.totpSecret;
    final qr = c.totpQr;
    return _Group(
      palette: p,
      title: tr('Xác thực hai lớp', 'Two-step verification'),
      children: [
        _Setting(
          palette: p,
          title: enabled ? tr('Đang bật', 'On') : tr('Đang tắt', 'Off'),
          note: tr(
            'Mỗi lần đăng nhập cần thêm mã 6 số từ Google Authenticator '
                'hoặc app tương tự.',
            'Each sign-in also asks for a 6-digit code from Google Authenticator or a similar app.',
          ),
          actions: [
            enabled
                ? _button(
                    p,
                    _disabling ? tr('Hủy', 'Cancel') : tr('Tắt', 'Turn off'),
                    _sending ? null : _toggleDisabling,
                  )
                : _button(
                    p,
                    tr('Bật xác thực hai lớp', 'Turn on two-step verification'),
                    c.generateTotp,
                  ),
          ],
        ),
        if (enabled && _disabling)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SpyFieldLabel(
                  palette: p,
                  label: tr(
                    'Nhập mã 6 số trong app xác thực để tắt',
                    'Enter the code from your authenticator app to turn it off',
                  ),
                ),
                _codeRow(p, _disable, busy: _sending),
              ],
            ),
          ),
        if (secret != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (qr != null) ...[
                  SpyFieldLabel(
                    palette: p,
                    label: tr(
                      'Quét mã này bằng app xác thực',
                      'Scan this code with your authenticator app',
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: QrCodeView(
                      modulesPerSide: qr.$1,
                      modules: qr.$2,
                      semanticLabel: tr(
                        'Mã QR để thêm Spytify vào app xác thực',
                        'QR code that adds Spytify to your authenticator app',
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                SpyFieldLabel(
                  palette: p,
                  label: qr != null
                      ? tr(
                          'Hoặc nhập khóa này bằng tay',
                          'Or enter this key by hand',
                        )
                      : tr(
                          'Nhập khóa này vào app xác thực',
                          'Enter this key in your authenticator app',
                        ),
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
                _codeRow(p, _verify),
                if (c.totpVerified != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    c.totpVerified!
                        ? tr('Mã đúng.', 'Code is correct.')
                        : tr(
                            'Mã chưa đúng, thử lại nhé.',
                            'Wrong code. Try again.',
                          ),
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
          title: tr('Cập nhật', 'Updates'),
          children: [
            _Setting(
              palette: p,
              title: 'Spytify $kSpytifyVersionLabel',
              note: switch (update?.hasUpdate) {
                true => tr(
                  'Đã có bản mới trên GitHub.',
                  'A new version is on GitHub.',
                ),
                false => tr(
                  'Bạn đang dùng bản mới nhất.',
                  'You have the latest version.',
                ),
                null => tr(
                  'Kiểm tra bản mới nhất trên GitHub.',
                  'Check GitHub for the latest version.',
                ),
              },
              actions: [
                _button(
                  p,
                  tr('Kiểm tra bản mới', 'Check for updates'),
                  () => c.checkForUpdate(),
                  busy: c.updateChecking,
                ),
                _button(
                  p,
                  tr('Sửa và cài lại', 'Repair and reinstall'),
                  c.updateChecking
                      ? null
                      : () => c.checkForUpdate(forceRepair: true),
                ),
              ],
            ),
          ],
        ),
        // Điện thoại không có khay hệ thống, khởi động cùng máy hay Discord.
        if (!Platform.isIOS && !Platform.isAndroid)
          _Group(
            palette: p,
            title: tr('Trên máy tính', 'On this computer'),
            children: [
              _ToggleSetting(
                palette: p,
                title: tr('Khởi động cùng máy', 'Open at startup'),
                note: tr(
                  'Tự mở Spytify khi bật máy.',
                  'Open Spytify when the computer starts.',
                ),
                value: c.launchAtStartup,
                onChanged: c.setLaunchAtStartup,
              ),
              // Bản Linux chưa có khay hệ thống, đóng cửa sổ là thoát.
              if (!Platform.isLinux)
                _ToggleSetting(
                  palette: p,
                  title: Platform.isMacOS
                      ? tr(
                          'Chạy tiếp khi đóng cửa sổ',
                          'Keep running when closed',
                        )
                      : tr(
                          'Chạy ngầm ở khay hệ thống',
                          'Keep running in the tray',
                        ),
                  note: Platform.isMacOS
                      ? tr(
                          'Đóng cửa sổ thì nhạc vẫn phát. Bấm icon ở Dock để mở lại.',
                          'Music keeps playing after you close the window. Click the Dock icon to reopen it.',
                        )
                      : tr(
                          'Bấm nút đóng thì app ẩn xuống khay và nhạc vẫn phát.',
                          'Closing the window hides the app in the tray and music keeps playing.',
                        ),
                  value: c.minimizeToTray,
                  onChanged: c.setMinimizeToTray,
                ),
              _ToggleSetting(
                palette: p,
                title: tr(
                  'Hiện bài đang nghe trên Discord',
                  'Show what you play on Discord',
                ),
                note: tr(
                  'Bạn bè trên Discord thấy bài bạn đang phát.',
                  'Discord friends see the song you are playing.',
                ),
                value: c.discordRpcEnabled,
                onChanged: (value) => c.setDiscordRpc(value, c.discordClientId),
              ),
              _ToggleSetting(
                palette: p,
                title: tr(
                  'Dừng tiến trình app khi chạy nền',
                  'Pause app processes in background',
                ),
                note: tr(
                  'Tạm dừng hiệu ứng sóng, tuyết và cập nhật ngầm khi bạn bấm ra ngoài cửa sổ để tiết kiệm CPU/pin. Tắt đi nếu muốn app luôn chạy mượt khi chuyển sang cửa sổ khác.',
                  'Pause wave effects, snow, and background polling when unfocused to save CPU/battery. Turn off to keep the app running smoothly in the background.',
                ),
                value: c.pauseInBackground,
                onChanged: c.setPauseInBackground,
              ),
              _ToggleSetting(
                palette: p,
                title: tr(
                  'Spy Jam: Không nhận tin nhắn & cuộc gọi từ người lạ',
                  'Spy Jam: Block messages & calls from strangers',
                ),
                note: tr(
                  'Chỉ nhận tin nhắn và cuộc gọi riêng từ người đã kết bạn. Cuộc gọi riêng luôn yêu cầu đã là bạn bè.',
                  'Only receive direct messages and calls from friends. Private calls always require being friends.',
                ),
                value: c.spyJamBlockStrangers,
                onChanged: c.setSpyJamBlockStrangers,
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
    final top = widget.controller.recap?.topArtists.firstOrNull;
    if (top != null) return top.name;
    final counts = <String, int>{};
    for (final track in widget.controller.history) {
      final artist = track.artist.trim();
      if (artist.isNotEmpty) counts[artist] = (counts[artist] ?? 0) + 1;
    }
    if (counts.isEmpty) return tr('Chưa có', 'None yet');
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
              (
                tr('Lượt nghe', 'Plays'),
                '${c.recap?.totalPlays ?? c.history.length}',
              ),
              (tr('Bài yêu thích', 'Liked songs'), '${c.favorites.length}'),
              (tr('Nghe nhiều nhất', 'Most played'), _topArtist()),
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
            label: tr('Xem Spytify Recap', 'View Spytify Recap'),
            icon: Icons.auto_awesome_rounded,
            primary: true,
            onTap: () => showListeningRecap(context, c),
          ),
        ),
        const SizedBox(height: 26),
        Text(
          tr('Vừa nghe', 'Just played'),
          style: spyDisplayStyle(p, size: 22),
        ),
        const SizedBox(height: 8),
        if (recent.isEmpty)
          Text(
            tr(
              'Chưa có gì ở đây. Nghe một bài là bài đó sẽ hiện ra.',
              'Nothing here yet. Play a song and it will show up.',
            ),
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
                  ? tr('Thu gọn', 'Show less')
                  : tr(
                      'Xem tất cả ${c.history.length} bài',
                      'See all ${c.history.length} songs',
                    ),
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
          title: tr('Hướng dẫn', 'Guide'),
          children: [
            _Setting(
              palette: p,
              title: tr('Làm quen với Spytify', 'Get to know Spytify'),
              note: tr(
                'Bấm thử từng phần ngay trên app. Xem lại chặng nào cũng được.',
                'Try each part right in the app. Replay any chapter.',
              ),
              actions: [
                _button(
                  p,
                  tr('Mở hướng dẫn', 'Open guide'),
                  () => showOnboardingModal(context, c),
                  primary: true,
                ),
              ],
            ),
            _Setting(
              palette: p,
              title: tr('Phím tắt', 'Keyboard shortcuts'),
              note: tr(
                'Điều khiển nhạc bằng bàn phím.',
                'Control music from the keyboard.',
              ),
              actions: [
                _button(
                  p,
                  tr('Xem phím tắt', 'View shortcuts'),
                  () => showShortcutsDialog(context, p),
                ),
              ],
            ),
            _ToggleSetting(
              palette: p,
              title: tr(
                'Mở Spytify Recap sau khi cập nhật',
                'Open Spytify Recap after updates',
              ),
              note: tr(
                'Tự hiện khi vừa cài hoặc vừa lên bản mới.',
                'Shows after installing or updating.',
              ),
              value: c.showOnboardingOnInstallOrUpdate,
              onChanged: c.setShowOnboardingOnInstallOrUpdate,
            ),
          ],
        ),
        _Group(
          palette: p,
          title: tr('Liên hệ', 'Contact'),
          children: [
            _Setting(
              palette: p,
              title: tr('Email hỗ trợ', 'Support email'),
              note: _supportEmail,
              actions: [
                _button(
                  p,
                  tr('Sao chép', 'Copy'),
                  () => _copy(
                    context,
                    _supportEmail,
                    tr('Đã sao chép email.', 'Email copied.'),
                  ),
                ),
                _button(
                  p,
                  tr('Gửi yêu cầu', 'Send request'),
                  () => showSupportTicketDialog(context, c),
                ),
              ],
            ),
            _Setting(
              palette: p,
              title: tr('Trang web và mã nguồn', 'Website and source code'),
              note: tr(
                'www.spytify.stream, làm bởi AnhDangTuTien.',
                'www.spytify.stream, made by AnhDangTuTien.',
              ),
              actions: [
                _button(
                  p,
                  tr('Trang web', 'Website'),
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
              title: tr('Thông tin máy', 'System info'),
              note: [
                ...c.systemInfoLines,
                tr(
                  'Gửi kèm khi báo lỗi.',
                  'Include this when you report a bug.',
                ),
              ].join('\n'),
              actions: [
                _button(
                  p,
                  tr('Sao chép', 'Copy'),
                  () => _copy(
                    context,
                    c.systemInfoLines.join('\n'),
                    tr('Đã sao chép thông tin máy.', 'System info copied.'),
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
