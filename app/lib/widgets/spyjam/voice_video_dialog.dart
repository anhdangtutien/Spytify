import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:spytify_ferrum/services/voice_room_server.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/voice_settings.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/animated_popover.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';
import 'package:spytify_ferrum/widgets/spy_material.dart';
import 'package:spytify_ferrum/widgets/livekit_room_host.dart';
import 'package:spytify_ferrum/widgets/spyjam/option_card.dart';
import 'package:spytify_ferrum/widgets/spyjam/screen_share_dialog.dart';
import 'package:webview_windows/webview_windows.dart';

Future<void> showVoiceVideoSettingsDialog(
  BuildContext context,
  FerrumController controller,
) => showDialog<void>(
  context: context,
  builder: (_) => _VoiceVideoDialog(controller: controller),
);

class _VoiceVideoDialog extends StatefulWidget {
  const _VoiceVideoDialog({required this.controller});

  final FerrumController controller;

  @override
  State<_VoiceVideoDialog> createState() => _VoiceVideoDialogState();
}

class _VoiceVideoDialogState extends State<_VoiceVideoDialog> {
  final VoiceRoomServer _server = VoiceRoomServer(
    captureFrame: () => throw StateError(
      tr(
        'Trang này không chia sẻ màn hình.',
        "This page doesn't share a screen.",
      ),
    ),
  );
  final ValueNotifier<double> _level = ValueNotifier(0);
  WebviewController? _view;
  StreamSubscription<dynamic>? _messages;
  VoiceDevices? _devices;
  String? _micError;
  String? _cameraError;
  bool _previewing = false;
  bool _unavailable = false;

  FerrumController get c => widget.controller;
  VoiceSettings get _settings => c.voiceSettings;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb && Platform.isWindows && c.rustReady) {
      unawaited(_open());
    } else {
      _unavailable = true;
    }
  }

  @override
  void dispose() {
    unawaited(_messages?.cancel());
    unawaited(_view?.dispose());
    unawaited(_server.close());
    _level.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final view = WebviewController();
    try {
      await view.initialize();
      await view.setBackgroundColor(Colors.black);
      await view.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
      final page = await _server.openDeviceTest();
      if (!mounted) {
        await view.dispose();
        await _server.close();
        return;
      }
      _messages = view.webMessage.listen(_onMessage);
      setState(() => _view = view);
      await view.loadUrl(page);
    } catch (_) {
      if (mounted) setState(() => _unavailable = true);
    }
  }

  void _onMessage(dynamic raw) {
    final data = raw is String ? jsonDecode(raw) : raw;
    if (data is! Map || !mounted) return;
    switch (data['type']) {
      case 'ready':
        _call('openMic', _settings.toJson());
      case 'devices':
        setState(() => _devices = VoiceDevices.fromJson(data));
      case 'level':
        _level.value = (data['value'] as num).toDouble();
      case 'mic':
        setState(
          () => _micError = data['ok'] == true
              ? null
              : tr(
                  'Không mở được micro. Kiểm tra dây cắm và quyền micro của Windows.',
                  "Couldn't open the microphone. Check the cable and the Windows microphone permission.",
                ),
        );
      case 'camera':
        setState(
          () => _cameraError = data['ok'] == true
              ? null
              : tr(
                  'Không mở được camera. Có thể app khác đang dùng.',
                  "Couldn't open the camera. Another app may be using it.",
                ),
        );
    }
  }

  void _call(String name, Object? argument) => unawaited(
    _view?.executeScript('spyDevices.$name(${jsonEncode(argument)}); null'),
  );

  void _change(VoiceSettings next, {bool reopenMic = false}) {
    setState(() => c.voiceSettings = next);
    if (reopenMic) _call('openMic', next.toJson());
  }

  void _togglePreview() {
    setState(() {
      _previewing = !_previewing;
      _cameraError = null;
    });
    _call('openCamera', _previewing ? _settings.cameraLabel : null);
  }

  @override
  Widget build(BuildContext context) {
    final p = c.palette;
    final s = _settings;
    return SpyDialog(
      palette: p,
      title: tr('Thoại và video', 'Voice and video'),
      width: 560,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_unavailable)
            Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: Text(
                voiceRunsInBrowser
                    ? tr(
                        'Phòng thoại chạy trong trình duyệt. Bạn chọn micro, loa và camera trong cài đặt của trình duyệt đó.',
                        "Voice rooms run in your browser. Choose the microphone, speakers and camera in that browser's settings.",
                      )
                    : tr(
                        'Chưa đọc được micro, loa và camera trên máy này.',
                        "Couldn't read this device's microphones, speakers and cameras.",
                      ),
                style: TextStyle(
                  fontSize: 15,
                  height: 1.4,
                  color: p.textSecondary,
                ),
              ),
            ),
          _title(p, tr('Micro', 'Microphone')),
          _DevicePicker(
            palette: p,
            label: tr('Micro', 'Microphone'),
            devices: _devices?.mics,
            selected: s.micLabel,
            enabled: !_unavailable,
            onChanged: (label) =>
                _change(s.copyWith(micLabel: label), reopenMic: true),
          ),
          const SizedBox(height: 12),
          _LevelMeter(palette: p, level: _level),
          if (_micError != null)
            SpyDialogError(palette: p, message: _micError!),
          const SizedBox(height: 8),
          _VolumeRow(
            palette: p,
            label: tr('Độ to của micro', 'Microphone volume'),
            value: s.micVolume,
            onChanged: (value) {
              _change(s.copyWith(micVolume: value));
              _call('setMicVolume', value);
            },
          ),
          SpySwitchRow(
            palette: p,
            title: tr('Lọc tiếng ồn', 'Noise suppression'),
            subtitle: tr(
              'Giảm tiếng quạt và tiếng gõ phím.',
              'Reduces fan and keyboard noise.',
            ),
            value: s.noiseSuppression,
            onChanged: (value) =>
                _change(s.copyWith(noiseSuppression: value), reopenMic: true),
          ),
          SpySwitchRow(
            palette: p,
            title: tr('Chống vọng', 'Echo cancellation'),
            subtitle: tr(
              'Nên bật khi bạn nghe bằng loa ngoài.',
              'Turn on when you use speakers.',
            ),
            value: s.echoCancellation,
            onChanged: (value) =>
                _change(s.copyWith(echoCancellation: value), reopenMic: true),
          ),
          const SizedBox(height: 28),
          _title(p, tr('Loa', 'Speakers')),
          _DevicePicker(
            palette: p,
            label: tr('Loa', 'Speakers'),
            devices: _devices?.speakers,
            selected: s.speakerLabel,
            enabled: !_unavailable,
            onChanged: (label) => _change(s.copyWith(speakerLabel: label)),
          ),
          const SizedBox(height: 8),
          _VolumeRow(
            palette: p,
            label: tr('Độ to của mọi người', "Everyone's volume"),
            value: s.speakerVolume,
            onChanged: (value) => _change(s.copyWith(speakerVolume: value)),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: SpyPillButton(
              palette: p,
              label: tr('Phát thử', 'Play test sound'),
              onTap: _view == null
                  ? null
                  : () => _call('testSpeaker', _settings.toJson()),
            ),
          ),
          const SizedBox(height: 28),
          _title(p, 'Camera'),
          _DevicePicker(
            palette: p,
            label: 'Camera',
            devices: _devices?.cameras,
            selected: s.cameraLabel,
            enabled: !_unavailable,
            onChanged: (label) {
              _change(s.copyWith(cameraLabel: label));
              if (_previewing) _call('openCamera', label);
            },
          ),
          if (_view != null) ...[
            const SizedBox(height: 12),
            // Trang thử thiết bị luôn phải có trên cây thì micro mới chạy.
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                height: _previewing ? 280 : 1,
                child: Opacity(
                  opacity: _previewing ? 1 : 0,
                  child: Webview(
                    _view!,
                    permissionRequested: allowVoiceDevices,
                  ),
                ),
              ),
            ),
          ],
          if (_cameraError != null)
            SpyDialogError(palette: p, message: _cameraError!),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: SpyPillButton(
              palette: p,
              label: _previewing
                  ? tr('Tắt xem thử', 'Stop preview')
                  : tr('Xem thử camera', 'Preview camera'),
              onTap: _view == null ? null : _togglePreview,
            ),
          ),
          const SizedBox(height: 28),
          _title(p, tr('Chia sẻ màn hình', 'Share screen')),
          ScreenShareQuality(
            palette: p,
            resolution: c.screenShareResolution,
            fps: c.screenShareFps,
            canShare1080p: c.canShare1080p,
            maxFps: c.maxScreenShareFps,
            onChanged: (resolution, fps) => setState(
              () => c.updateScreenShareConfig(resolution: resolution, fps: fps),
            ),
          ),
        ],
      ),
    );
  }

  Widget _title(SpyPalette p, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(text, style: spyDisplayStyle(p, size: 20)),
  );
}

/// Ô chọn thiết bị, bấm vào thì mở danh sách thiết bị thật của máy.
class _DevicePicker extends StatelessWidget {
  const _DevicePicker({
    required this.palette,
    required this.label,
    required this.devices,
    required this.selected,
    required this.enabled,
    required this.onChanged,
  });

  final SpyPalette palette;
  final String label;

  /// `null` khi chưa đọc xong.
  final List<String>? devices;
  final String selected;
  final bool enabled;
  final ValueChanged<String> onChanged;

  static String get _fallback => tr('Mặc định của máy', 'System default');

  Future<void> _open(BuildContext context, List<String> devices) async {
    final picked = await showSpyAnchoredPopover<String>(
      anchorContext: context,
      palette: palette,
      minWidth: 320,
      maxWidth: 460,
      items: [
        for (final device in ['', ...devices])
          SpyPopoverItem(
            value: device,
            label: device.isEmpty ? _fallback : device,
            selected: device == selected,
          ),
      ],
    );
    if (picked != null && picked != selected) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final devices = this.devices;
    final missing =
        selected.isNotEmpty && devices != null && !devices.contains(selected);
    final text = enabled && devices == null
        ? tr('Đang tìm thiết bị...', 'Looking for devices...')
        : selected.isEmpty
        ? _fallback
        : missing
        ? tr('$selected (chưa cắm)', '$selected (not connected)')
        : selected;
    return Semantics(
      button: true,
      label: '$label: $text',
      excludeSemantics: true,
      child: Material(
        color: p.surfaceElevated,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: devices == null ? null : () => _open(context, devices),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      color: devices == null ? p.textSecondary : p.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 22,
                  color: p.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Thước báo micro có đang thu được tiếng không.
class _LevelMeter extends StatelessWidget {
  const _LevelMeter({required this.palette, required this.level});

  static const _bars = 32;

  final SpyPalette palette;
  final ValueNotifier<double> level;

  @override
  Widget build(BuildContext context) => Semantics(
    label: tr('Mức tiếng của micro', 'Microphone level'),
    child: SizedBox(
      height: 20,
      child: ValueListenableBuilder(
        valueListenable: level,
        builder: (_, value, _) => Row(
          children: [
            for (var i = 0; i < _bars; i++) ...[
              if (i > 0) const SizedBox(width: 4),
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: i < value * _bars
                        ? palette.accent
                        : palette.surfaceElevated,
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _VolumeRow extends StatelessWidget {
  const _VolumeRow({
    required this.palette,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final SpyPalette palette;
  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final percent = '${(value * 100).round()}%';
    return Row(
      children: [
        Expanded(
          flex: 2,
          child: Text(
            label,
            style: TextStyle(fontSize: 15, color: p.textPrimary),
          ),
        ),
        Expanded(
          flex: 3,
          child: Slider(
            value: value.clamp(0, 2),
            max: 2,
            divisions: 40,
            activeColor: p.textPrimary,
            inactiveColor: p.textPrimary.withValues(alpha: 0.24),
            semanticFormatterCallback: (_) => percent,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 52,
          child: Text(
            percent,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 15,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: p.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}
