import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/src/rust/spyjam.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';

Future<void> showCreateSpyJamServerDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette palette,
) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.74),
    builder: (_) =>
        _CreateServerDialog(controller: controller, palette: palette),
  );
}

class _Template {
  const _Template(this.emoji, this.title, this.description, this.serverName);
  final String emoji;
  final String title;
  final String description;
  final String serverName;
}

const _templates = [
  _Template(
    '⚡',
    'Cyber Lounge',
    'Trạm phát Synthwave, Cyberpunk Beat...',
    'Cyber Lounge',
  ),
  _Template(
    '☕',
    'Lofi Chill Hub',
    'Không gian thư thái, học tập, đọc sách...',
    'Lofi Chill Hub',
  ),
  _Template(
    '🍸',
    'Bar & Nightclub',
    'Quầy Bar sôi động, EDM, Deep House,...',
    'Bar & Nightclub',
  ),
  _Template(
    '🎧',
    'Tự do sáng tạo',
    'Tự đặt tên, biểu tượng và màu sắc theo...',
    'Server của tôi',
  ),
];

class _CreateServerDialog extends StatefulWidget {
  const _CreateServerDialog({required this.controller, required this.palette});

  final FerrumController controller;
  final SpyPalette palette;

  @override
  State<_CreateServerDialog> createState() => _CreateServerDialogState();
}

class _CreateServerDialogState extends State<_CreateServerDialog> {
  final TextEditingController _joinCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController(
    text: _templates[0].serverName,
  );
  final TextEditingController _descCtrl = TextEditingController(
    text: 'Trạm phát Synthwave, Cyberpunk Beats',
  );
  int _selected = 0;
  int _step = 0;
  String _selectedEmoji = _templates[0].emoji;
  String _selectedAccent = '#4DFF94';
  bool _busy = false;

  static const _createEmojis = [
    '⚡',
    '☕',
    '🍸',
    '🎧',
    '🪩',
    '🚀',
    '💎',
    '🐉',
    '🔥',
    '🌸',
  ];

  static const _step3Accents = [
    '#4DFF94',
    '#22D3EE',
    '#F43F5E',
    '#10B981',
    '#8B5CF6',
    '#F59E0B',
    '#E4E4E7',
    '#4ADE80',
  ];

  @override
  void dispose() {
    _joinCtrl.dispose();
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(fontSize: 12)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _nextStep() {
    if (_step == 0) {
      final t = _templates[_selected];
      _nameCtrl.text = t.serverName;
      _descCtrl.text = t.description.replaceAll('...', '');
      _selectedEmoji = t.emoji;
      setState(() => _step = 1);
    } else if (_step == 1) {
      setState(() => _step = 2);
    }
  }

  Future<void> _finishCreate() async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await widget.controller.createSpyJamServer(
      name: _nameCtrl.text.trim().isEmpty
          ? _templates[_selected].serverName
          : _nameCtrl.text.trim(),
      iconText: _selectedEmoji,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      Navigator.of(context).pop();
    } else {
      _snack('Cần backend SpyJam để tạo server mới.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final subtitle = switch (_step) {
      1 => 'Đặt tên máy chủ và chọn biểu tượng / logo',
      2 => 'Tùy biến màu theme & xem trước diện mạo',
      _ => 'Chọn phong cách mẫu hoặc dán link mời tham gia',
    };
    final accentColor = _parseHexColor(_selectedAccent) ?? p.accent;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        width: 510,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: p.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 40,
              offset: const Offset(0, 18),
            ),
          ],
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.border),
                      color: p.surfaceElevated,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.add_rounded,
                      size: 18,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Tạo Server Spy Jam',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(color: p.border),
                              ),
                              child: Text(
                                'Bước ${_step + 1}/3',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w600,
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          subtitle,
                          style: TextStyle(fontSize: 11, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đóng',
                    onPressed: () => Navigator.of(context).pop(),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    iconSize: 15,
                    color: p.textMuted,
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    Expanded(
                      child: Container(
                        height: 3,
                        decoration: BoxDecoration(
                          color: i <= _step ? p.textPrimary : p.border,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    if (i < 2) const SizedBox(width: 6),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              if (_step == 0) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: p.border),
                    color: p.surfaceElevated.withValues(alpha: 0.35),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Hoặc tham gia nhanh bằng link mời',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 34,
                              child: TextField(
                                controller: _joinCtrl,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: p.textPrimary,
                                ),
                                decoration: InputDecoration(
                                  hintText: 'Dán link spytify://station/join/...',
                                  hintStyle: TextStyle(
                                    fontSize: 11.5,
                                    color: p.textMuted,
                                  ),
                                  filled: true,
                                  fillColor: p.surface,
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 9,
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: BorderSide(color: p.border),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: BorderSide(color: p.accent),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            height: 34,
                            child: FilledButton(
                              onPressed: () async {
                                final link = _joinCtrl.text.trim();
                                if (link.isEmpty) {
                                  _snack('Hãy dán link mời để tham gia.');
                                  return;
                                }
                                final ok = await widget.controller
                                    .joinSpyJamByInvite(link);
                                if (!context.mounted) return;
                                if (ok) {
                                  Navigator.of(context).pop();
                                } else {
                                  _snack('Link mời không hợp lệ.');
                                }
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor:
                                    p.isLight ? p.textPrimary : Colors.white,
                                foregroundColor: p.isLight
                                    ? Colors.white
                                    : const Color(0xFF111116),
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                              ),
                              child: const Text(
                                'Tham gia',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Chọn phong cách trạm sóng mẫu',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                LayoutBuilder(
                  builder: (context, constraints) {
                    const gap = 8.0;
                    final w = (constraints.maxWidth - gap) / 2;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: List.generate(_templates.length, (i) {
                        final t = _templates[i];
                        final selected = i == _selected;
                        return SizedBox(
                          width: w,
                          child: InkWell(
                            onTap: () => setState(() => _selected = i),
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              height: 80,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: p.surfaceElevated.withValues(alpha: 0.3),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: selected ? p.textPrimary : p.border,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        t.emoji,
                                        style: const TextStyle(fontSize: 13),
                                      ),
                                      const Spacer(),
                                      if (selected)
                                        Container(
                                          width: 16,
                                          height: 16,
                                          decoration: const BoxDecoration(
                                            color: Color(0xFF22C55E),
                                            shape: BoxShape.circle,
                                          ),
                                          alignment: Alignment.center,
                                          child: const Icon(
                                            Icons.check_rounded,
                                            size: 11,
                                            color: Colors.white,
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    t.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    t.description,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: p.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                    );
                  },
                ),
              ] else if (_step == 1) ...[
                Text(
                  'Tên máy chủ / Trạm sóng',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _nameCtrl,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: p.background,
                    isDense: true,
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: p.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: p.accent),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Mô tả trạm sóng',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _descCtrl,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: p.background,
                    isDense: true,
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: p.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: p.accent),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Logo / Biểu tượng Máy Chủ',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: p.surfaceElevated,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.border),
                      ),
                      child: Text(
                        _selectedEmoji,
                        style: const TextStyle(fontSize: 16),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final img = await Win32Bridge.pickImageFile();
                        if (img != null) {
                          _snack('Đã chọn ảnh logo: $img');
                        } else {
                          _snack('Tải ảnh Logo lên máy chủ cần backend SpyJam.');
                        }
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.textPrimary,
                        side: BorderSide(color: p.border),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.upload_rounded, size: 14),
                      label: const Text(
                        'Tải ảnh Logo',
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _selectedEmoji = '🎧'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.textPrimary,
                        side: BorderSide(color: p.border),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(
                        Icons.headphones_rounded,
                        size: 14,
                        color: Color(0xFF22C55E),
                      ),
                      label: const Text(
                        'Spy Logo',
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _createEmojis.map((em) {
                    final active = _selectedEmoji == em;
                    return InkWell(
                      onTap: () => setState(() => _selectedEmoji = em),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        width: 30,
                        height: 30,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: p.surfaceElevated.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: active ? p.accent : p.border,
                          ),
                        ),
                        child: Text(em, style: const TextStyle(fontSize: 14)),
                      ),
                    );
                  }).toList(),
                ),
              ] else ...[
                Text(
                  'Màu chủ đạo',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final hex in _step3Accents)
                      InkWell(
                        onTap: () => setState(() => _selectedAccent = hex),
                        customBorder: const CircleBorder(),
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _parseHexColor(hex) ?? Colors.white,
                            border: Border.all(
                              color: _selectedAccent == hex
                                  ? p.textPrimary
                                  : Colors.white24,
                              width: _selectedAccent == hex ? 2 : 1,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: _selectedAccent == hex
                              ? const Icon(
                                  Icons.check_rounded,
                                  size: 14,
                                  color: Color(0xFF09090B),
                                )
                              : null,
                        ),
                      ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: p.background,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.border),
                      ),
                      child: Text(
                        _selectedAccent,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Xem trước máy chủ',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: p.background.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.border),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: accentColor.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: accentColor.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Text(
                          _selectedEmoji,
                          style: const TextStyle(fontSize: 18),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    _nameCtrl.text.trim().isEmpty
                                        ? 'Server mới'
                                        : _nameCtrl.text.trim(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: p.success.withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    'Mới',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: p.success,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _descCtrl.text.trim(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: _step == 0
                        ? () => Navigator.of(context).pop()
                        : () => setState(() => _step -= 1),
                    style: TextButton.styleFrom(
                      backgroundColor: p.surfaceElevated,
                      foregroundColor: p.textPrimary,
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 9,
                      ),
                    ),
                    child: Text(
                      _step == 0 ? 'Hủy' : 'Quay lại',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed:
                        _busy ? null : (_step < 2 ? _nextStep : _finishCreate),
                    style: FilledButton.styleFrom(
                      backgroundColor: p.isLight ? p.textPrimary : Colors.white,
                      foregroundColor: p.isLight
                          ? Colors.white
                          : const Color(0xFF111116),
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 9,
                      ),
                    ),
                    icon: Icon(
                      _step < 2
                          ? Icons.arrow_forward_rounded
                          : Icons.check_rounded,
                      size: 13,
                    ),
                    iconAlignment:
                        _step < 2 ? IconAlignment.end : IconAlignment.start,
                    label: Text(
                      _step < 2 ? 'Tiếp tục' : 'Tạo máy chủ',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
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

Future<void> showSpyJamServerSettingsDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette palette, {
  required String serverId,
}) {
  final server = controller.spyServers
      .where((s) => s.id == serverId)
      .firstOrNull;
  if (server == null) return Future.value();
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.74),
    builder: (_) => _ServerSettingsDialog(
      controller: controller,
      palette: palette,
      server: server,
    ),
  );
}

const _logoChoices = ['⚡', '🍸', '☕', '🎧', '🚀', '💎', '🔥', '🎮', '🎤', '🌸'];
const _accentChoices = [
  '#22D3EE',
  '#F43F5E',
  '#22C55E',
  '#D946EF',
  '#F59E0B',
  '#8B5CF6',
  '#FFFFFF',
  '#4ADE80',
];

Color? _parseHexColor(String value) {
  var hex = value.trim().replaceAll('#', '');
  if (hex.length == 3) {
    hex = '${hex[0]}${hex[0]}${hex[1]}${hex[1]}${hex[2]}${hex[2]}';
  }
  if (hex.length != 6) return null;
  final parsed = int.tryParse(hex, radix: 16);
  if (parsed == null) return null;
  return Color(0xFF000000 | parsed);
}

class _ServerSettingsDialog extends StatefulWidget {
  const _ServerSettingsDialog({
    required this.controller,
    required this.palette,
    required this.server,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final SpyJamServerDto server;

  @override
  State<_ServerSettingsDialog> createState() => _ServerSettingsDialogState();
}

class _ServerSettingsDialogState extends State<_ServerSettingsDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _nickCtrl;
  late final TextEditingController _accentCtrl;
  final TextEditingController _newTagCtrl = TextEditingController();
  int _tab = 0;
  final ScrollController _serverScrollController = ScrollController();
  final GlobalKey _serverViewportKey = GlobalKey();
  bool _isProgrammaticServerScroll = false;
  final List<GlobalKey> _serverSectionKeys = List.generate(
    5,
    (_) => GlobalKey(),
  );
  int _logoIndex = 0;

  void _onServerScroll() {
    if (_isProgrammaticServerScroll ||
        !mounted ||
        !_serverScrollController.hasClients) {
      return;
    }
    final pos = _serverScrollController.position;
    if (pos.maxScrollExtent > 0 && pos.pixels >= pos.maxScrollExtent - 24) {
      if (_tab != 4) setState(() => _tab = 4);
      return;
    }
    final viewportBox =
        _serverViewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewportBox == null || !viewportBox.attached) return;
    final viewportTop = viewportBox.localToGlobal(Offset.zero).dy;

    var active = 0;
    for (var i = 0; i < _serverSectionKeys.length; i++) {
      final box =
          _serverSectionKeys[i].currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      final dy = box.localToGlobal(Offset.zero).dy - viewportTop;
      if (dy <= 120) active = i;
    }
    if (active != _tab) setState(() => _tab = active);
  }

  void _jumpToServerSection(int idx) {
    setState(() => _tab = idx);
    _isProgrammaticServerScroll = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _serverSectionKeys[idx].currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: 0.02,
        ).whenComplete(() {
          if (mounted) _isProgrammaticServerScroll = false;
        });
      } else {
        _isProgrammaticServerScroll = false;
      }
    });
  }
  int _memberLimit = 10;
  bool _allowInvites = true;
  String _selectedAccent = '#22C55E';
  final Set<String> _selectedTags = {};
  final Set<String> _invitedFriends = {};
  final List<(String, Color)> _serverTags = [
    ('🎵 Yêu Âm Nhạc', Color(0xFF06B6D4)),
    ('☕ Chill / Lofi', Color(0xFF10B981)),
    ('🎮 Gamer', Color(0xFF8B5CF6)),
    ('🔥 Phonk Master', Color(0xFFEF4444)),
    ('⚡ Cyberpunk', Color(0xFFF59E0B)),
    ('🌙 Cú Đêm', Color(0xFFA855F7)),
    ('🎧 Audiophile', Color(0xFFEC4899)),
    ('🎹 Beatmaker', Color(0xFF3B82F6)),
  ];

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    final id = widget.server.id;
    _nameCtrl = TextEditingController(text: widget.server.name);
    _descCtrl = TextEditingController(text: c.spyServerDescriptions[id] ?? '');
    _nickCtrl = TextEditingController(
      text: c.spyServerNicknames[id] ?? 'Minh Anh',
    );
    _selectedAccent = c.spyServerAccents[id] ?? '#22C55E';
    _accentCtrl = TextEditingController(text: _selectedAccent);
    _memberLimit = c.spyServerMemberLimits[id] ?? 10;
    _allowInvites = c.spyServerAllowInvites[id] ?? true;
    final logoIdx = _logoChoices.indexOf(widget.server.iconText);
    _logoIndex = logoIdx >= 0 ? logoIdx : 0;
    _serverScrollController.addListener(_onServerScroll);
  }

  @override
  void dispose() {
    _serverScrollController.removeListener(_onServerScroll);
    _serverScrollController.dispose();
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _nickCtrl.dispose();
    _accentCtrl.dispose();
    _newTagCtrl.dispose();
    super.dispose();
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(fontSize: 12)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _save() {
    widget.controller.updateSpyJamServerSettings(
      serverId: widget.server.id,
      name: _nameCtrl.text,
      iconText: _logoChoices[_logoIndex],
      description: _descCtrl.text,
      memberLimit: _memberLimit,
      accent: _accentCtrl.text.trim().isEmpty
          ? _selectedAccent
          : _accentCtrl.text.trim(),
      nickname: _nickCtrl.text,
      allowInvites: _allowInvites,
    );
    Navigator.of(context).pop();
  }

  Widget _label(SpyPalette p, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6, top: 12),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: p.textSecondary,
        ),
      ),
    );
  }

  Widget _input(SpyPalette p, TextEditingController ctrl) {
    return SizedBox(
      height: 38,
      child: TextField(
        controller: ctrl,
        style: TextStyle(fontSize: 12, color: p.textPrimary),
        decoration: InputDecoration(
          filled: true,
          fillColor: p.surfaceElevated.withValues(alpha: 0.4),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: p.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: p.accent),
          ),
        ),
      ),
    );
  }

  Widget _overview(SpyPalette p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Tổng quan máy chủ',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'Chỉnh sửa tên, mô tả, logo, màu nhấn và giới hạn hoạt động của máy chủ.',
          style: TextStyle(fontSize: 11.5, color: p.textMuted),
        ),
        _label(p, 'Tên máy chủ'),
        _input(p, _nameCtrl),
        _label(p, 'Mô tả máy chủ'),
        _input(p, _descCtrl),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _label(p, 'Logo máy chủ'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: p.surfaceElevated,
                          border: Border.all(color: p.border),
                        ),
                        child: Text(
                          _logoChoices[_logoIndex],
                          style: const TextStyle(fontSize: 16),
                        ),
                      ),
                      OutlinedButton(
                        onPressed: () async {
                          final img = await Win32Bridge.pickImageFile();
                          if (!context.mounted) return;
                          _toast(
                            img != null
                                ? 'Đã chọn ảnh logo: $img'
                                : 'Chưa chọn tệp ảnh nào.',
                          );
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.textPrimary,
                          side: BorderSide(color: p.border),
                          shape: const StadiumBorder(),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                        child: const Text(
                          'Tải ảnh lên',
                          style: TextStyle(fontSize: 11),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => setState(() => _logoIndex = 3),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.textPrimary,
                          side: BorderSide(color: p.border),
                          shape: const StadiumBorder(),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                        icon: const Icon(
                          Icons.headphones_rounded,
                          size: 13,
                          color: Color(0xFF22C55E),
                        ),
                        label: const Text(
                          'Logo Spy Jam',
                          style: TextStyle(fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: List.generate(_logoChoices.length, (i) {
                      final selected = i == _logoIndex;
                      return InkWell(
                        onTap: () => setState(() => _logoIndex = i),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          width: 28,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: p.surfaceElevated.withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: selected ? p.accent : p.border,
                            ),
                          ),
                          child: Text(
                            _logoChoices[i],
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                      );
                    }),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _label(p, 'Giới hạn thành viên'),
                  Container(
                    height: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: p.surfaceElevated.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: p.border),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        value: _memberLimit,
                        isExpanded: true,
                        dropdownColor: p.surface,
                        style: TextStyle(fontSize: 11.5, color: p.textPrimary),
                        icon: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: p.textSecondary,
                        ),
                        items:
                            const [
                              (10, '10 thành viên (Phòng kín)'),
                              (25, '25 thành viên'),
                              (50, '50 thành viên'),
                              (100, '100 thành viên'),
                            ].map((e) {
                              return DropdownMenuItem<int>(
                                value: e.$1,
                                child: Text(e.$2),
                              );
                            }).toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _memberLimit = v);
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        _label(p, 'Màu nhấn máy chủ'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final hex in _accentChoices)
              InkWell(
                onTap: () => setState(() {
                  _selectedAccent = hex;
                  _accentCtrl.text = hex;
                }),
                customBorder: const CircleBorder(),
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _parseHexColor(hex) ?? Colors.white,
                    border: Border.all(
                      color: _selectedAccent == hex
                          ? p.textPrimary
                          : Colors.white24,
                      width: _selectedAccent == hex ? 2 : 1,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: _selectedAccent == hex
                      ? Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: hex == '#FFFFFF' || hex == '#22D3EE'
                              ? const Color(0xFF111116)
                              : Colors.white,
                        )
                      : null,
                ),
              ),
            SizedBox(
              width: 96,
              height: 32,
              child: TextField(
                controller: _accentCtrl,
                style: TextStyle(fontSize: 11, color: p.textPrimary),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: p.surfaceElevated.withValues(alpha: 0.4),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 8,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: p.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: p.accent),
                  ),
                ),
              ),
            ),
          ],
        ),
        _label(p, 'Biệt danh của bạn trong máy chủ này'),
        _input(p, _nickCtrl),
        const SizedBox(height: 5),
        Text(
          'Biệt danh này chỉ hiển thị khi bạn nhắn tin hoặc tham gia phòng thoại trong máy chủ này.',
          style: TextStyle(fontSize: 10.5, color: p.textMuted),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.border),
            color: p.surfaceElevated.withValues(alpha: 0.3),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Cho phép thành viên tự do mời người khác',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Bất kỳ ai trong server đều có thể tạo và gửi link mời tham gia.',
                      style: TextStyle(fontSize: 10.5, color: p.textMuted),
                    ),
                  ],
                ),
              ),
              Transform.scale(
                scale: 0.75,
                child: Switch(
                  value: _allowInvites,
                  activeTrackColor: p.accent,
                  onChanged: (v) => setState(() => _allowInvites = v),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _membersTab(SpyPalette p) {
    const members = [
      ('Rythm', 'ON-DEMAND DJ', '@usr_music_bot', 'Sẵn sàng nhận lệnh /play', true, false),
      ('Minh Anh', 'CHỦ SERVER', null, 'Sẵn sàng', false, true),
      ('Mai Linh', 'THÀNH VIÊN', null, 'Sẵn sàng', false, false),
      ('Tuấn', 'THÀNH VIÊN', null, 'Sẵn sàng', false, false),
      ('Linh', 'THÀNH VIÊN', null, 'Sẵn sàng', false, false),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Thành viên & Bot',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Danh sách thành viên (${members.length} / $_memberLimit)',
                    style: TextStyle(fontSize: 11.5, color: p.textMuted),
                  ),
                ],
              ),
            ),
            OutlinedButton.icon(
              onPressed: () =>
                  showBotCustomizerDialog(context, widget.controller, p),
              style: OutlinedButton.styleFrom(
                foregroundColor: p.textPrimary,
                side: BorderSide(color: p.border),
                shape: const StadiumBorder(),
              ),
              icon: const Icon(Icons.add_rounded, size: 14),
              label: const Text(
                'Tạo / Tùy biến Bot',
                style: TextStyle(fontSize: 11.5),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        for (final m in members)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: p.surfaceElevated.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: m.$5 ? p.accent.withValues(alpha: 0.2) : p.surfaceElevated,
                    border: Border.all(color: p.border),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    m.$5 ? Icons.smart_toy_outlined : Icons.person_outline_rounded,
                    size: 16,
                    color: m.$5 ? p.accent : p.textPrimary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            m.$1,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: m.$6
                                  ? const Color(0x33F59E0B)
                                  : p.background,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: m.$6
                                    ? const Color(0x66F59E0B)
                                    : p.border,
                              ),
                            ),
                            child: Text(
                              m.$2,
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: m.$6
                                    ? const Color(0xFFFBBF24)
                                    : p.textSecondary,
                              ),
                            ),
                          ),
                          if (m.$3 != null)
                            Text(
                              m.$3!,
                              style: TextStyle(
                                fontSize: 10.5,
                                color: p.textMuted,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        m.$4,
                        style: TextStyle(fontSize: 11, color: p.textMuted),
                      ),
                    ],
                  ),
                ),
                if (!m.$6)
                  IconButton(
                    onPressed: () =>
                        _toast('Tùy chọn thành viên ${m.$1} cần backend SpyJam.'),
                    icon: Icon(
                      Icons.more_vert_rounded,
                      size: 16,
                      color: p.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _tagsTab(SpyPalette p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Tag & Sở thích (${_selectedTags.length})',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'Chọn các tag bạn muốn hiển thị trên hồ sơ của mình trong máy chủ này. Bấm vào tag để chọn hoặc bỏ chọn.',
          style: TextStyle(fontSize: 11.5, color: p.textMuted),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 8.0;
            final w = (constraints.maxWidth - gap) / 2;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: _serverTags.map((tag) {
                final selected = _selectedTags.contains(tag.$1);
                return SizedBox(
                  width: w,
                  child: InkWell(
                    onTap: () => setState(() {
                      if (selected) {
                        _selectedTags.remove(tag.$1);
                      } else {
                        _selectedTags.add(tag.$1);
                      }
                    }),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? tag.$2.withValues(alpha: 0.14)
                            : p.surfaceElevated.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selected ? tag.$2 : p.border,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: tag.$2,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              tag.$1,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: tag.$2,
                              ),
                            ),
                          ),
                          if (selected)
                            Icon(Icons.check_rounded, size: 14, color: tag.$2),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            );
          },
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: () => _toast(
              'Đã lưu ${_selectedTags.length} tag sở thích cho ${widget.server.name}.',
            ),
            style: FilledButton.styleFrom(
              backgroundColor: p.isLight ? p.textPrimary : Colors.white,
              foregroundColor: p.isLight
                  ? Colors.white
                  : const Color(0xFF09090B),
              shape: const StadiumBorder(),
            ),
            icon: const Icon(Icons.check_rounded, size: 15),
            label: const Text(
              'Lưu tag sở thích',
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Divider(height: 1, color: p.border),
        const SizedBox(height: 14),
        Text(
          'Quản lý tag sở thích của máy chủ',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'Chủ server có thể tạo các tag sở thích riêng để thành viên lựa chọn khi vào server.',
          style: TextStyle(fontSize: 11, color: p.textMuted),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: p.surfaceElevated.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: p.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 36,
                  child: TextField(
                    controller: _newTagCtrl,
                    style: TextStyle(fontSize: 12, color: p.textPrimary),
                    decoration: InputDecoration(
                      hintText: 'vd: Rocker, Audiophile, Gamer...',
                      hintStyle: TextStyle(fontSize: 11.5, color: p.textMuted),
                      filled: true,
                      fillColor: p.background,
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () {
                  final raw = _newTagCtrl.text.trim();
                  if (raw.isEmpty) return;
                  setState(() {
                    _serverTags.add((raw, p.accent));
                    _selectedTags.add(raw);
                    _newTagCtrl.clear();
                  });
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: p.textPrimary,
                  side: BorderSide(color: p.border),
                ),
                icon: const Icon(Icons.add_rounded, size: 15),
                label: const Text('Thêm tag', style: TextStyle(fontSize: 11.5)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _inviteTab(SpyPalette p) {
    final inviteLink = 'spytify://station/join/${widget.server.id}';
    const friends = [
      ('DJ CyberHawk', '@cyberhawk', 'DJ / HOST · After Dark - Mr.Kitty', false),
      ('NeonSamurai', '@neonsamurai', 'PRODUCER · Phonk Radio 24/7', false),
      ('Luna Lofi', '@lunalofi', 'CHILL HOST · Lofi Girl Radio 24/7', false),
      ('Rythm', '@rythm', 'ON-DEMAND DJ', true),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Mời bạn bè vào máy chủ',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'Chia sẻ liên kết bên dưới hoặc mời trực tiếp từ danh sách bạn bè của bạn.',
          style: TextStyle(fontSize: 11.5, color: p.textMuted),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: p.background,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.border),
                ),
                child: SelectableText(
                  inviteLink,
                  style: TextStyle(fontSize: 12, color: p.textPrimary),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: inviteLink));
                _toast('Đã sao chép link mời: $inviteLink');
              },
              style: FilledButton.styleFrom(
                backgroundColor: p.isLight ? p.textPrimary : Colors.white,
                foregroundColor: p.isLight
                    ? Colors.white
                    : const Color(0xFF09090B),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: const Icon(Icons.copy_rounded, size: 14),
              label: const Text(
                'Sao chép link',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Text(
              'Danh sách bạn bè (29)',
              style: TextStyle(fontSize: 11.5, color: p.textMuted),
            ),
            const Spacer(),
            Text(
              'Trạng thái',
              style: TextStyle(fontSize: 11.5, color: p.textMuted),
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (final f in friends)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: p.surfaceElevated.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: p.surfaceElevated,
                  child: Text(
                    f.$1[0],
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '${f.$1} ',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                            TextSpan(
                              text: f.$2,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        f.$3,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10.5, color: p.textMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (f.$4 || _invitedFriends.contains(f.$1))
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: p.success.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: p.success.withValues(alpha: 0.4)),
                    ),
                    child: Text(
                      f.$4 ? '✓ Đã tham gia' : '✓ Đã gửi lời mời',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: p.success,
                      ),
                    ),
                  )
                else
                  OutlinedButton.icon(
                    onPressed: () {
                      setState(() => _invitedFriends.add(f.$1));
                      _toast('Đã gửi lời mời tới ${f.$1}.');
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.textPrimary,
                      side: BorderSide(color: p.border),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 14),
                    label: const Text(
                      'Gửi lời mời',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _dangerTab(SpyPalette p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Vùng nguy hiểm',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: p.danger,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'Hành động không thể hoàn tác đối với toàn bộ máy chủ và lịch sử trò chuyện.',
          style: TextStyle(fontSize: 11.5, color: p.textMuted),
        ),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.danger.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.danger.withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.gpp_maybe_outlined, size: 16, color: p.danger),
                  const SizedBox(width: 8),
                  Text(
                    'Xóa máy chủ vĩnh viễn',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: p.danger,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Nhấn nút bên dưới sẽ xóa ngay lập tức máy chủ này và toàn bộ lịch sử tin nhắn.',
                style: TextStyle(fontSize: 11.5, color: p.textSecondary),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      backgroundColor: p.surface,
                      title: Text(
                        'Xác nhận xóa ${widget.server.name}?',
                        style: TextStyle(fontSize: 15, color: p.danger),
                      ),
                      content: Text(
                        'Toàn bộ kênh và tin nhắn trong máy chủ này sẽ không thể khôi phục.',
                        style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(false),
                          child: Text('Hủy', style: TextStyle(color: p.textSecondary)),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.of(ctx).pop(true),
                          style: FilledButton.styleFrom(
                            backgroundColor: p.danger,
                            foregroundColor: Colors.white,
                          ),
                          child: const Text('Xóa máy chủ'),
                        ),
                      ],
                    ),
                  );
                  if (ok == true && mounted) {
                    _toast('Xóa máy chủ trên máy chủ thực cần kết nối backend SpyJam.');
                  }
                },
                style: FilledButton.styleFrom(
                  backgroundColor: p.danger,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.delete_outline_rounded, size: 15),
                label: const Text(
                  'Xóa máy chủ',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final tabs = const [
      (Icons.tune_rounded, 'Tổng quan', null),
      (Icons.group_outlined, 'Thành viên & Bot', '5'),
      (Icons.sell_outlined, 'Tag & Sở thích', null),
      (Icons.person_add_alt_1_outlined, 'Mời bạn bè', null),
      (Icons.warning_amber_rounded, 'Vùng nguy hiểm', null),
    ];
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        width: 880,
        height: 620,
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: p.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 40,
              offset: const Offset(0, 18),
            ),
          ],
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 16, 14),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      color: p.surfaceElevated,
                      border: Border.all(color: p.border),
                    ),
                    child: Text(
                      widget.server.iconText,
                      style: const TextStyle(fontSize: 16),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Cài đặt máy chủ: ${widget.server.name}',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(color: p.border),
                              ),
                              child: Text(
                                'Chủ máy chủ',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w600,
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Quản lý thông tin máy chủ, thành viên, tag và quyền truy cập',
                          style: TextStyle(fontSize: 11, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đóng',
                    onPressed: () => Navigator.of(context).pop(),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    iconSize: 15,
                    color: p.textMuted,
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: p.border),
            Expanded(
              child: Row(
                children: [
                  Container(
                    width: 196,
                    padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
                    decoration: BoxDecoration(
                      border: Border(right: BorderSide(color: p.border)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                          child: Text(
                            'CÀI ĐẶT MÁY CHỦ',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.8,
                              color: p.textMuted,
                            ),
                          ),
                        ),
                        for (var i = 0; i < tabs.length; i++)
                          InkWell(
                            onTap: () => _jumpToServerSection(i),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 4),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: _tab == i
                                    ? p.surfaceElevated
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 3,
                                    height: 14,
                                    decoration: BoxDecoration(
                                      color: _tab == i
                                          ? (i == 4 ? p.danger : p.accent)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  Icon(
                                    tabs[i].$1,
                                    size: 14,
                                    color: i == 4
                                        ? p.danger
                                        : (_tab == i
                                              ? p.textPrimary
                                              : p.textSecondary),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      tabs[i].$2,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: _tab == i
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: i == 4
                                            ? p.danger
                                            : (_tab == i
                                                  ? p.textPrimary
                                                  : p.textSecondary),
                                      ),
                                    ),
                                  ),
                                  if (tabs[i].$3 != null)
                                    Text(
                                      tabs[i].$3!,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: p.textMuted,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      key: _serverViewportKey,
                      controller: _serverScrollController,
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          KeyedSubtree(
                            key: _serverSectionKeys[0],
                            child: _overview(p),
                          ),
                          const SizedBox(height: 24),
                          Divider(height: 1, color: p.border),
                          const SizedBox(height: 20),
                          KeyedSubtree(
                            key: _serverSectionKeys[1],
                            child: _membersTab(p),
                          ),
                          const SizedBox(height: 24),
                          Divider(height: 1, color: p.border),
                          const SizedBox(height: 20),
                          KeyedSubtree(
                            key: _serverSectionKeys[2],
                            child: _tagsTab(p),
                          ),
                          const SizedBox(height: 24),
                          Divider(height: 1, color: p.border),
                          const SizedBox(height: 20),
                          KeyedSubtree(
                            key: _serverSectionKeys[3],
                            child: _inviteTab(p),
                          ),
                          const SizedBox(height: 24),
                          Divider(height: 1, color: p.border),
                          const SizedBox(height: 20),
                          KeyedSubtree(
                            key: _serverSectionKeys[4],
                            child: _dangerTab(p),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: p.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(
                      'Hủy',
                      style: TextStyle(fontSize: 12, color: p.textSecondary),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: p.accent,
                      foregroundColor: p.onAccent,
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                    ),
                    child: const Text(
                      'Lưu thay đổi',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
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

Future<void> showBotCustomizerDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette palette,
) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.74),
    builder: (_) =>
        _BotCustomizerDialog(controller: controller, palette: palette),
  );
}

class _BotCustomizerDialog extends StatefulWidget {
  const _BotCustomizerDialog({
    required this.controller,
    required this.palette,
  });

  final FerrumController controller;
  final SpyPalette palette;

  @override
  State<_BotCustomizerDialog> createState() => _BotCustomizerDialogState();
}

class _BotCustomizerDialogState extends State<_BotCustomizerDialog> {
  final TextEditingController _nameCtrl = TextEditingController(text: 'Rythm DJ');
  String _prefix = '/';
  String _mode = 'DJ Tự động';
  String _emoji = '🤖';
  Color _accent = const Color(0xFF4DFF94);

  static const _prefixes = ['/', '!', '.'];
  static const _modes = ['DJ Tự động', 'Trợ lý tìm nhạc', 'Chào mừng'];
  static const _emojis = ['🤖', '🎧', '💿', '⚡', '🦊', '🚀'];
  static const _colors = [
    Color(0xFF4DFF94),
    Color(0xFF38BDF8),
    Color(0xFFF43F5E),
    Color(0xFF8B5CF6),
    Color(0xFFF59E0B),
  ];

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Dialog(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: p.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: _accent.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _accent.withValues(alpha: 0.45)),
                    ),
                    alignment: Alignment.center,
                    child: Text(_emoji, style: const TextStyle(fontSize: 17)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Tạo / Tùy biến Bot',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: IconButton.styleFrom(
                      minimumSize: const Size(28, 28),
                      padding: EdgeInsets.zero,
                    ),
                    icon: Icon(Icons.close_rounded, size: 18, color: p.textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'Tên Bot',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _nameCtrl,
                style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                decoration: const InputDecoration(
                  hintText: 'Nhập tên Bot...',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Tiền tố lệnh',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: _prefixes.map((pr) {
                  final sel = _prefix == pr;
                  return ChoiceChip(
                    label: Text(pr),
                    selected: sel,
                    onSelected: (_) => setState(() => _prefix = pr),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              Text(
                'Chế độ hoạt động',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: _modes.map((m) {
                  final sel = _mode == m;
                  return ChoiceChip(
                    label: Text(m, style: const TextStyle(fontSize: 11.5)),
                    selected: sel,
                    onSelected: (_) => setState(() => _mode = m),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              Text(
                'Biểu tượng & Màu nhấn',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ..._emojis.map((em) {
                    final sel = _emoji == em;
                    return InkWell(
                      onTap: () => setState(() => _emoji = em),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        width: 32,
                        height: 32,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: sel
                              ? p.accent.withValues(alpha: 0.18)
                              : p.surfaceElevated,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: sel ? p.accent : p.border,
                          ),
                        ),
                        child: Text(em, style: const TextStyle(fontSize: 15)),
                      ),
                    );
                  }),
                  const SizedBox(width: 6),
                  ..._colors.map((c) {
                    final sel = _accent == c;
                    return InkWell(
                      onTap: () => setState(() => _accent = c),
                      customBorder: const CircleBorder(),
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: sel ? p.textPrimary : Colors.transparent,
                            width: 2,
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.textSecondary,
                      side: BorderSide(color: p.border),
                    ),
                    child: const Text('Hủy'),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: () {
                      final botName = _nameCtrl.text.trim().isEmpty
                          ? 'Rythm DJ'
                          : _nameCtrl.text.trim();
                      final messenger = ScaffoldMessenger.maybeOf(context);
                      Navigator.of(context).pop();
                      messenger?.showSnackBar(
                        SnackBar(
                          content: Text(
                            'Đã lưu Bot "$botName" ($_prefix · $_mode).',
                            style: const TextStyle(fontSize: 12),
                          ),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: p.accent,
                      foregroundColor: p.onAccent,
                    ),
                    icon: const Icon(Icons.check_rounded, size: 15),
                    label: const Text('Lưu cấu hình Bot'),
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

Future<void> showSpyJamInviteDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette palette, {
  required bool isVoice,
  required String channelName,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.74),
    builder: (_) => _SpyJamInviteDialog(
      controller: controller,
      palette: palette,
      isVoice: isVoice,
      channelName: channelName,
    ),
  );
}

class _SpyJamInviteDialog extends StatefulWidget {
  const _SpyJamInviteDialog({
    required this.controller,
    required this.palette,
    required this.isVoice,
    required this.channelName,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final bool isVoice;
  final String channelName;

  @override
  State<_SpyJamInviteDialog> createState() => _SpyJamInviteDialogState();
}

class _SpyJamInviteDialogState extends State<_SpyJamInviteDialog> {
  final Set<String> _invited = <String>{};

  static const _friends = <({String name, String status})>[
    (name: 'Mai Linh', status: 'Đang nghe nhạc cùng SpyJam'),
    (name: 'Minh Anh', status: 'Trực tuyến'),
    (name: 'Hoàng Nam', status: 'Đang rảnh'),
    (name: 'Khánh Vy', status: 'Trực tuyến'),
  ];

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final roomSlug = widget.channelName.replaceAll(' ', '-').toLowerCase();
    final link =
        'spytify://station/join/${widget.isVoice ? 'voice' : 'chat'}/$roomSlug';

    return Dialog(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: p.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: p.accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: p.accent.withValues(alpha: 0.35),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      widget.isVoice
                          ? Icons.record_voice_over_rounded
                          : Icons.person_add_alt_1_rounded,
                      size: 16,
                      color: p.accent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.isVoice
                          ? 'Mời vào phòng thoại'
                          : 'Mời vào phòng chat',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: IconButton.styleFrom(
                      minimumSize: const Size(28, 28),
                      padding: EdgeInsets.zero,
                    ),
                    icon: Icon(Icons.close_rounded, size: 18, color: p.textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: p.surfaceElevated,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: p.border),
                  ),
                  child: Text(
                    '${widget.isVoice ? '🔊' : '#'} ${widget.channelName}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: p.surfaceElevated.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        link,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontFamily: 'monospace',
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: link));
                        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Đã sao chép liên kết mời.',
                              style: TextStyle(fontSize: 12),
                            ),
                            duration: Duration(seconds: 2),
                          ),
                        );
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: p.accent,
                        foregroundColor: p.onAccent,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        minimumSize: Size.zero,
                      ),
                      child: const Text(
                        'Sao chép',
                        style: TextStyle(fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              ..._friends.map((f) {
                final done = _invited.contains(f.name);
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: p.surfaceElevated.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: p.border),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 15,
                        backgroundColor: p.accent.withValues(alpha: 0.2),
                        child: Text(
                          f.name[0],
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: p.accent,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              f.name,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                            Text(
                              f.status,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton(
                        onPressed: () {
                          setState(() {
                            if (done) {
                              _invited.remove(f.name);
                            } else {
                              _invited.add(f.name);
                            }
                          });
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: done ? p.accent : p.textPrimary,
                          side: BorderSide(
                            color: done ? p.accent : p.border,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          minimumSize: Size.zero,
                        ),
                        child: Text(
                          done ? 'Đã mời' : 'Mời',
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showVoiceVideoSettingsDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette palette,
) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.74),
    builder: (_) =>
        _VoiceVideoSettingsDialog(controller: controller, palette: palette),
  );
}

class _VoiceVideoSettingsDialog extends StatefulWidget {
  const _VoiceVideoSettingsDialog({
    required this.controller,
    required this.palette,
  });

  final FerrumController controller;
  final SpyPalette palette;

  @override
  State<_VoiceVideoSettingsDialog> createState() =>
      _VoiceVideoSettingsDialogState();
}

class _VoiceVideoSettingsDialogState extends State<_VoiceVideoSettingsDialog> {
  int _tab = 0; // 0: Microphone, 1: Loa & Tai nghe, 2: Lọc tạp âm, 3: Chia sẻ màn hình
  final ScrollController _voiceScrollController = ScrollController();
  final GlobalKey _voiceViewportKey = GlobalKey();
  bool _isProgrammaticVoiceScroll = false;
  final List<GlobalKey> _voiceSectionKeys = List.generate(4, (_) => GlobalKey());

  @override
  void initState() {
    super.initState();
    _voiceScrollController.addListener(_onVoiceScroll);
  }

  @override
  void dispose() {
    _voiceScrollController.removeListener(_onVoiceScroll);
    _voiceScrollController.dispose();
    super.dispose();
  }

  void _onVoiceScroll() {
    if (_isProgrammaticVoiceScroll ||
        !mounted ||
        !_voiceScrollController.hasClients) {
      return;
    }
    final pos = _voiceScrollController.position;
    if (pos.maxScrollExtent > 0 && pos.pixels >= pos.maxScrollExtent - 24) {
      if (_tab != 3) setState(() => _tab = 3);
      return;
    }
    final viewportBox =
        _voiceViewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewportBox == null || !viewportBox.attached) return;
    final viewportTop = viewportBox.localToGlobal(Offset.zero).dy;

    var active = 0;
    for (var i = 0; i < _voiceSectionKeys.length; i++) {
      final box =
          _voiceSectionKeys[i].currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      final dy = box.localToGlobal(Offset.zero).dy - viewportTop;
      if (dy <= 120) active = i;
    }
    if (active != _tab) setState(() => _tab = active);
  }

  void _jumpToVoiceSection(int idx) {
    setState(() => _tab = idx);
    _isProgrammaticVoiceScroll = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _voiceSectionKeys[idx].currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: 0.02,
        ).whenComplete(() {
          if (mounted) _isProgrammaticVoiceScroll = false;
        });
      } else {
        _isProgrammaticVoiceScroll = false;
      }
    });
  }
  String _inputDevice = 'Mặc định hệ thống (Default Microphone)';
  String _outputDevice = 'Mặc định hệ thống (Default Speakers)';
  double _inputVolume = 1.0;
  double _outputVolume = 1.0;
  bool _testingMic = false;
  bool _rnnoise = true;
  bool _echoCancel = true;
  String _shareQuality = '1080p · 60fps';
  bool _shareSystemAudio = true;

  static const _tabs = <({String label, IconData icon})>[
    (label: 'Microphone', icon: Icons.mic_none_rounded),
    (label: 'Loa & Tai nghe', icon: Icons.volume_up_outlined),
    (label: 'Lọc tạp âm', icon: Icons.tune_rounded),
    (label: 'Chia sẻ màn hình', icon: Icons.monitor_outlined),
  ];

  void _resetDefaults() {
    setState(() {
      _inputDevice = 'Mặc định hệ thống (Default Microphone)';
      _outputDevice = 'Mặc định hệ thống (Default Speakers)';
      _inputVolume = 1.0;
      _outputVolume = 1.0;
      _testingMic = false;
      _rnnoise = true;
      _echoCancel = true;
      _shareQuality = '1080p · 60fps';
      _shareSystemAudio = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Dialog(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: p.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 520),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 14, 14),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: p.surfaceElevated,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.border),
                    ),
                    alignment: Alignment.center,
                    child: Icon(Icons.tune_rounded, size: 17, color: p.textPrimary),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Cài đặt Thoại & Video',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          'Cấu hình micro, loa, lọc tạp âm và chia sẻ màn hình',
                          style: TextStyle(fontSize: 11, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: IconButton.styleFrom(
                      minimumSize: const Size(28, 28),
                      padding: EdgeInsets.zero,
                    ),
                    icon: Icon(Icons.close_rounded, size: 18, color: p.textMuted),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: p.border),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 176,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      border: Border(right: BorderSide(color: p.border)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < _tabs.length; i++)
                          InkWell(
                            onTap: () => _jumpToVoiceSection(i),
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 4),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: _tab == i
                                    ? p.surfaceElevated.withValues(alpha: 0.85)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 3,
                                    height: 16,
                                    decoration: BoxDecoration(
                                      color: _tab == i
                                          ? p.accent
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Icon(
                                    _tabs[i].icon,
                                    size: 14,
                                    color: _tab == i
                                        ? p.accent
                                        : p.textMuted,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _tabs[i].label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: _tab == i
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: _tab == i
                                            ? p.textPrimary
                                            : p.textSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      key: _voiceViewportKey,
                      controller: _voiceScrollController,
                      padding: const EdgeInsets.all(18),
                      child: _buildVoiceTabContent(p),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: p.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
              child: Row(
                children: [
                  TextButton(
                    onPressed: _resetDefaults,
                    child: Text(
                      'Khôi phục mặc định',
                      style: TextStyle(fontSize: 12, color: p.textMuted),
                    ),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: FilledButton.styleFrom(
                      backgroundColor:
                          p.isLight ? const Color(0xFF0F172A) : Colors.white,
                      foregroundColor:
                          p.isLight ? Colors.white : const Color(0xFF09090D),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 10,
                      ),
                    ),
                    child: const Text(
                      'Xong',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVoiceTabContent(SpyPalette p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KeyedSubtree(
          key: _voiceSectionKeys[0],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'MICROPHONE',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: p.textMuted,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.surfaceElevated.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Thiết bị đầu vào (Microphone)',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () {
                            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Đã quét lại danh sách Microphone.',
                                  style: TextStyle(fontSize: 12),
                                ),
                                duration: Duration(seconds: 2),
                              ),
                            );
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.textPrimary,
                            side: BorderSide(color: p.border),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            minimumSize: Size.zero,
                          ),
                          icon: const Icon(Icons.refresh_rounded, size: 13),
                          label: const Text('Quét lại', style: TextStyle(fontSize: 11)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: _inputDevice,
                      isExpanded: true,
                      decoration: const InputDecoration(isDense: true),
                      dropdownColor: p.surface,
                      items: const [
                        DropdownMenuItem(
                          value: 'Mặc định hệ thống (Default Microphone)',
                          child: Text('Mặc định hệ thống (Default Microphone)'),
                        ),
                        DropdownMenuItem(
                          value: 'Microphone USB Studio',
                          child: Text('Microphone USB Studio'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _inputDevice = v);
                      },
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Icon(Icons.mic_none_rounded, size: 14, color: p.textSecondary),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Âm Lượng Micro (Input Volume)',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: p.surface,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: p.border),
                          ),
                          child: Text(
                            '${(_inputVolume * 100).round()}%',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: () => setState(() => _inputVolume = 1.0),
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: p.border),
                            ),
                            child: Icon(
                              Icons.refresh_rounded,
                              size: 13,
                              color: p.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Slider(
                      value: _inputVolume,
                      onChanged: (v) => setState(() => _inputVolume = v),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(Icons.graphic_eq_rounded, size: 14, color: p.textSecondary),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Kiểm tra Micro thực tế (Live VU Meter)',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        OutlinedButton(
                          onPressed: () => setState(() => _testingMic = !_testingMic),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.textPrimary,
                            side: BorderSide(color: p.border),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            minimumSize: Size.zero,
                          ),
                          child: Text(
                            _testingMic ? 'Dừng thử Mic' : 'Bắt đầu thử Mic',
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: _testingMic ? (0.42 * _inputVolume).clamp(0.05, 1.0) : 0.0,
                        minHeight: 6,
                        backgroundColor: p.surface,
                        valueColor: AlwaysStoppedAnimation(p.success),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Nhấn "Bắt đầu thử Mic" rồi nói vào mic để kiểm tra',
                            style: TextStyle(fontSize: 10.5, color: p.textMuted),
                          ),
                        ),
                        Text(
                          'Ngưỡng kích hoạt: 14',
                          style: TextStyle(fontSize: 10.5, color: p.textMuted),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        KeyedSubtree(
          key: _voiceSectionKeys[1],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'LOA & TAI NGHE',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: p.textMuted,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.surfaceElevated.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Thiết bị đầu ra (Output)',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: _outputDevice,
                      isExpanded: true,
                      decoration: const InputDecoration(isDense: true),
                      dropdownColor: p.surface,
                      items: const [
                        DropdownMenuItem(
                          value: 'Mặc định hệ thống (Default Speakers)',
                          child: Text('Mặc định hệ thống (Default Speakers)'),
                        ),
                        DropdownMenuItem(
                          value: 'Tai nghe Studio (WASAPI)',
                          child: Text('Tai nghe Studio (WASAPI)'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _outputDevice = v);
                      },
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Âm lượng đầu ra',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                        Text(
                          '${(_outputVolume * 100).round()}%',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    Slider(
                      value: _outputVolume,
                      onChanged: (v) => setState(() => _outputVolume = v),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        KeyedSubtree(
          key: _voiceSectionKeys[2],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'LỌC TẠP ÂM & XỬ LÝ GIỌNG',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: p.textMuted,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.surfaceElevated.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.border),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: Column(
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _rnnoise,
                        activeThumbColor: p.accent,
                        title: Text(
                          'Khử tiếng ồn AI (RNNoise)',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          'Loại bỏ tiếng quạt gió, bàn phím cơ và tạp âm nền',
                          style: TextStyle(fontSize: 11, color: p.textMuted),
                        ),
                        onChanged: (v) => setState(() => _rnnoise = v),
                      ),
                      Divider(height: 12, color: p.border),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _echoCancel,
                        activeThumbColor: p.accent,
                        title: Text(
                          'Triệt vọng (Echo Cancellation)',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          'Ngăn tiếng nhạc lọt ngược vào micro khi dùng loa ngoài',
                          style: TextStyle(fontSize: 11, color: p.textMuted),
                        ),
                        onChanged: (v) => setState(() => _echoCancel = v),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        KeyedSubtree(
          key: _voiceSectionKeys[3],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'CHIA SẺ MÀN HÌNH',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: p.textMuted,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.surfaceElevated.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.border),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Độ phân giải & Tốc độ khung hình',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: ['1080p · 60fps', '720p · 30fps'].map((q) {
                          return ChoiceChip(
                            label: Text(q, style: const TextStyle(fontSize: 11.5)),
                            selected: _shareQuality == q,
                            onSelected: (_) => setState(() => _shareQuality = q),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 10),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _shareSystemAudio,
                        activeThumbColor: p.accent,
                        title: Text(
                          'Chia sẻ âm thanh hệ thống',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        onChanged: (v) => setState(() => _shareSystemAudio = v),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

Future<void> showMemberProfileDialog(
  BuildContext context,
  FerrumController controller,
  SpyPalette palette, {
  required String name,
  required String handle,
  String role = 'Thành viên',
  VoidCallback? onMessage,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.7),
    builder: (_) => _MemberProfileDialog(
      controller: controller,
      palette: palette,
      name: name,
      handle: handle,
      role: role,
      onMessage: onMessage,
    ),
  );
}

class _MemberProfileDialog extends StatelessWidget {
  const _MemberProfileDialog({
    required this.controller,
    required this.palette,
    required this.name,
    required this.handle,
    required this.role,
    this.onMessage,
  });

  final FerrumController controller;
  final SpyPalette palette;
  final String name;
  final String handle;
  final String role;
  final VoidCallback? onMessage;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Dialog(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: p.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 76,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      const Color(0xFF1E293B),
                      p.accent.withValues(alpha: 0.45),
                    ],
                  ),
                ),
                alignment: Alignment.topRight,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Text(
                    role,
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Transform.translate(
                          offset: const Offset(0, -22),
                          child: Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: p.surfaceElevated,
                              border: Border.all(color: p.surface, width: 3),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              name.isEmpty ? '?' : name[0].toUpperCase(),
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: p.accent,
                              ),
                            ),
                          ),
                        ),
                        const Spacer(),
                        FilledButton(
                          onPressed: () {
                            Navigator.of(context).pop();
                            onMessage?.call();
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: p.isLight
                                ? const Color(0xFF0F172A)
                                : Colors.white,
                            foregroundColor: p.isLight
                                ? Colors.white
                                : const Color(0xFF09090D),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            minimumSize: Size.zero,
                          ),
                          child: const Text(
                            'Nhắn tin',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        OutlinedButton(
                          onPressed: () {
                            controller.toggleVoiceCall(roomName: 'DM · $name');
                            Navigator.of(context).pop();
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.textPrimary,
                            side: BorderSide(color: p.border),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            minimumSize: Size.zero,
                          ),
                          child: const Text(
                            'Gọi',
                            style: TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      name,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '@$handle',
                      style: TextStyle(fontSize: 11, color: p.textMuted),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Tiểu sử',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: p.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: p.surfaceElevated.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.border),
                      ),
                      child: Text(
                        'Thành viên Spytify từ hệ thống cộng đồng.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Sở thích · 0',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: p.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Chưa có thẻ sở thích.',
                      style: TextStyle(fontSize: 11, color: p.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
