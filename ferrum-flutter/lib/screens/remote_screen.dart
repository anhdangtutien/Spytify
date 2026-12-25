import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/services/remote/remote_client.dart';
import 'package:spytify_ferrum/services/remote/remote_wire.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/spy_controls.dart';
import 'package:spytify_ferrum/widgets/spy_dialog.dart';

/// Màn hình trên điện thoại để điều khiển nhạc đang phát trên máy tính.
Future<void> showRemoteScreen(
  BuildContext context,
  FerrumController controller, {
  RemoteClient? client,
}) => Navigator.of(context, rootNavigator: true).push(
  MaterialPageRoute<void>(
    builder: (_) => RemoteScreen(controller: controller, client: client),
  ),
);

class RemoteScreen extends StatefulWidget {
  const RemoteScreen({super.key, required this.controller, this.client});

  final FerrumController controller;

  /// Dùng khi thử nghiệm. Bình thường màn hình tự tạo và tự đóng kết nối.
  final RemoteClient? client;

  @override
  State<RemoteScreen> createState() => _RemoteScreenState();
}

class _RemoteScreenState extends State<RemoteScreen> {
  late final RemoteClient _client =
      widget.client ??
      RemoteClient(
        store: widget.controller.remoteStore,
        deviceName: _deviceName(),
      );
  late final AppLifecycleListener _lifecycle;
  bool _searched = false;

  String _deviceName() {
    final kind = Platform.isIOS ? 'iPhone' : 'Android';
    final session = widget.controller.authSession;
    final owner = session.authenticated ? session.displayName.trim() : '';
    return owner.isEmpty ? kind : '$kind · $owner';
  }

  String _tr(String vi, String en) =>
      widget.controller.locale == 'en' ? en : vi;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _client.retryNow);
    if (widget.client == null) unawaited(_open());
  }

  Future<void> _open() async {
    await _client.load();
    if (!mounted) return;
    final known = _client.pairedHosts;
    if (known.length == 1) {
      unawaited(_client.connect(known.first.id));
    } else {
      await _search();
    }
  }

  Future<void> _search() async {
    await _client.discover();
    if (mounted) setState(() => _searched = true);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    if (widget.client == null) _client.dispose();
    super.dispose();
  }

  void _choose(RemoteHostInfo host) {
    if (_client.isPaired(host.id)) {
      unawaited(_client.connect(host.id));
    } else {
      _askCode(host);
    }
  }

  Future<void> _askCode(RemoteHostInfo host) => showDialog<void>(
    context: context,
    builder: (_) => _PairDialog(
      client: _client,
      host: host,
      palette: widget.controller.palette,
      tr: _tr,
    ),
  );

  Future<void> _askAddress() async {
    final host = await showDialog<RemoteHostInfo>(
      context: context,
      builder: (_) => _AddressDialog(
        client: _client,
        palette: widget.controller.palette,
        tr: _tr,
      ),
    );
    if (host != null && mounted) _choose(host);
  }

  void _leaveHost() {
    _client.disconnect();
    unawaited(_search());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.controller, _client]),
      builder: (context, _) {
        final p = widget.controller.palette;
        final host = _client.current;
        final showPlayer =
            _client.link == RemoteLink.connected ||
            (_client.link == RemoteLink.lost && _client.playback.hasTrack);
        return Scaffold(
          backgroundColor: p.canvas,
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                _buildHeader(p, host),
                Expanded(
                  child: showPlayer
                      ? _RemotePlayerView(client: _client, palette: p, tr: _tr)
                      : host != null
                      ? _buildWaiting(p, host)
                      : _buildHosts(p),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader(SpyPalette p, RemoteHostInfo? host) {
    final status = switch (_client.link) {
      RemoteLink.connected => _tr('Đang kết nối', 'Connected'),
      RemoteLink.lost => _tr(
        'Mất kết nối, đang nối lại…',
        'Connection lost, reconnecting…',
      ),
      RemoteLink.connecting => _tr('Đang kết nối tới máy…', 'Connecting…'),
      RemoteLink.unpaired => _tr('Cần ghép đôi lại', 'Pair again'),
      RemoteLink.idle => null,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
      child: Row(
        children: [
          IconButton(
            tooltip: _tr('Đóng', 'Close'),
            onPressed: () => Navigator.of(context).pop(),
            color: p.textPrimary,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  host?.name ?? 'Remote',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: spyDisplayStyle(p, size: 22),
                ),
                if (host != null && status != null)
                  Text(
                    status,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: _client.link == RemoteLink.connected
                          ? p.success
                          : p.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
          if (host != null)
            IconButton(
              tooltip: _tr('Chọn máy tính khác', 'Choose another computer'),
              onPressed: _leaveHost,
              color: p.textPrimary,
              icon: const Icon(Icons.devices_rounded),
            ),
        ],
      ),
    );
  }

  Widget _buildWaiting(SpyPalette p, RemoteHostInfo host) {
    final unpaired = _client.link == RemoteLink.unpaired;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          children: [
            if (unpaired)
              Icon(Icons.link_off_rounded, size: 40, color: p.textMuted)
            else
              CircularProgressIndicator(color: p.accent),
            const SizedBox(height: 20),
            Text(
              unpaired
                  ? _tr(
                      'Máy tính này đã gỡ điện thoại của bạn. Lấy mã mới trên '
                          'máy tính để ghép đôi lại.',
                      'This computer removed your phone. Get a new code on '
                          'the computer to pair again.',
                    )
                  : _tr(
                      'Hãy mở Spytify trên máy tính, bật Remote và dùng chung '
                          'mạng Wi-Fi với điện thoại.',
                      'Open Spytify on the computer, turn on Remote and use '
                          'the same Wi-Fi as your phone.',
                    ),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                height: 1.45,
                color: p.textSecondary,
              ),
            ),
            if (unpaired) ...[
              const SizedBox(height: 20),
              SpyPillButton(
                palette: p,
                label: _tr('Nhập mã', 'Enter code'),
                primary: true,
                onTap: () => _askCode(host),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildHosts(SpyPalette p) {
    final found = _client.found;
    final hosts = [
      ...found,
      for (final h in _client.pairedHosts)
        if (!found.any((f) => f.id == h.id)) h,
    ];
    final searching = _client.searching || !_searched;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        24 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Text(
          _tr(
            'Chọn máy tính đang mở Spytify và đã bật Remote.',
            'Choose a computer that has Spytify open with Remote on.',
          ),
          style: TextStyle(fontSize: 15, height: 1.45, color: p.textSecondary),
        ),
        const SizedBox(height: 16),
        for (final h in hosts)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: p.surfaceElevated,
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                minTileHeight: 68,
                leading: Icon(Icons.computer_rounded, color: p.textPrimary),
                title: Text(
                  h.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                subtitle: Text(
                  !_client.isPaired(h.id)
                      ? _tr('Chưa ghép đôi', 'Not paired')
                      : found.any((f) => f.id == h.id)
                      ? _tr('Đã ghép đôi', 'Paired')
                      : _tr('Đã ghép đôi, chưa thấy', 'Paired, not found yet'),
                  style: TextStyle(fontSize: 14, color: p.textSecondary),
                ),
                trailing: _client.isPaired(h.id)
                    ? IconButton(
                        tooltip: _tr('Quên máy này', 'Forget this computer'),
                        onPressed: () => _client.forget(h.id),
                        color: p.textMuted,
                        icon: const Icon(Icons.close_rounded),
                      )
                    : null,
                onTap: () => _choose(h),
              ),
            ),
          ),
        if (searching)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Center(child: CircularProgressIndicator(color: p.accent)),
          )
        else ...[
          if (found.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                _tr(
                  'Chưa thấy máy nào. Nếu điện thoại hỏi quyền truy cập mạng '
                      'nội bộ, hãy cho phép rồi tìm lại.',
                  'No computer found yet. If your phone asks for local '
                      'network access, allow it and search again.',
                ),
                style: TextStyle(
                  fontSize: 15,
                  height: 1.45,
                  color: p.textPrimary,
                ),
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              SpyPillButton(
                palette: p,
                label: _tr('Tìm lại', 'Search again'),
                primary: true,
                onTap: _search,
              ),
              SpyPillButton(
                palette: p,
                label: _tr('Nhập địa chỉ', 'Enter address'),
                onTap: _askAddress,
              ),
            ],
          ),
        ],
      ],
    );
  }
}

typedef _Tr = String Function(String vi, String en);

class _PairDialog extends StatefulWidget {
  const _PairDialog({
    required this.client,
    required this.host,
    required this.palette,
    required this.tr,
  });

  final RemoteClient client;
  final RemoteHostInfo host;
  final SpyPalette palette;
  final _Tr tr;

  @override
  State<_PairDialog> createState() => _PairDialogState();
}

class _PairDialogState extends State<_PairDialog> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final tr = widget.tr;
    if (normalizeRemoteCode(_code.text).length != kRemoteCodeLength) {
      setState(
        () => _error = tr('Mã gồm 8 chữ và số.', 'The code has 8 characters.'),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      await widget.client.pair(widget.host, _code.text);
    } on RemoteException catch (e) {
      error = switch (e.code) {
        'bad_code' => tr(
          'Mã chưa đúng. Xem lại mã trên máy tính.',
          'Wrong code. Check the code on the computer.',
        ),
        'pairing_closed' => tr(
          'Mã đã hết hạn. Lấy mã mới trên máy tính.',
          'The code expired. Get a new one on the computer.',
        ),
        'version' => tr(
          'Hai máy đang dùng phiên bản Spytify khác nhau. Hãy cập nhật cả hai.',
          'The two devices run different Spytify versions. Update both.',
        ),
        _ => tr('Mất kết nối, hãy thử lại.', 'Connection lost, try again.'),
      };
    } catch (_) {
      error = tr(
        'Không kết nối được tới máy tính.',
        'Could not reach the computer.',
      );
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final tr = widget.tr;
    return SpyDialog(
      palette: p,
      title: tr('Ghép đôi', 'Pair'),
      subtitle: tr(
        'Nhập mã đang hiện trong mục Remote trên máy "${widget.host.name}".',
        'Enter the code shown under Remote on "${widget.host.name}".',
      ),
      dismissible: !_busy,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _code,
            autofocus: true,
            enabled: !_busy,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.characters,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9 -]')),
              LengthLimitingTextInputFormatter(10),
            ],
            onSubmitted: (_) => _submit(),
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
            decoration: spyFieldDecoration(p, hint: 'ABCD-2345'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(fontSize: 14, color: p.danger)),
          ],
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: tr('Kết nối', 'Connect'),
          primary: true,
          busy: _busy,
          height: 44,
          onTap: _submit,
        ),
      ],
    );
  }
}

class _AddressDialog extends StatefulWidget {
  const _AddressDialog({
    required this.client,
    required this.palette,
    required this.tr,
  });

  final RemoteClient client;
  final SpyPalette palette;
  final _Tr tr;

  @override
  State<_AddressDialog> createState() => _AddressDialogState();
}

class _AddressDialogState extends State<_AddressDialog> {
  final _address = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final target = RemoteClient.parseAddress(_address.text);
    if (target == null) {
      setState(
        () => _error = widget.tr(
          'Địa chỉ có dạng 192.168.1.5.',
          'The address looks like 192.168.1.5.',
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final host = await widget.client.probe(target.address, port: target.port);
    if (!mounted) return;
    if (host != null) {
      Navigator.of(context).pop(host);
      return;
    }
    setState(() {
      _busy = false;
      _error = widget.tr(
        'Không thấy Spytify ở địa chỉ này. Kiểm tra máy tính đã bật Remote và '
            'tường lửa Windows đã cho phép Spytify.',
        'No Spytify at this address. Check that Remote is on and that Windows '
            'Firewall allows Spytify.',
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return SpyDialog(
      palette: p,
      title: widget.tr('Nhập địa chỉ', 'Enter address'),
      subtitle: widget.tr(
        'Địa chỉ nằm dưới mã ghép đôi trên máy tính.',
        'The address is below the pairing code on the computer.',
      ),
      dismissible: !_busy,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SpyField(
            palette: p,
            controller: _address,
            hint: '192.168.1.5',
            autofocus: true,
            enabled: !_busy,
            keyboardType: TextInputType.url,
            onSubmitted: (_) => _submit(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(fontSize: 14, color: p.danger)),
          ],
        ],
      ),
      actions: [
        SpyPillButton(
          palette: p,
          label: widget.tr('Tiếp', 'Next'),
          primary: true,
          busy: _busy,
          height: 44,
          onTap: _submit,
        ),
      ],
    );
  }
}

class _RemotePlayerView extends StatelessWidget {
  const _RemotePlayerView({
    required this.client,
    required this.palette,
    required this.tr,
  });

  final RemoteClient client;
  final SpyPalette palette;
  final _Tr tr;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final c = client;
    final s = c.playback;
    final online = c.link == RemoteLink.connected;
    final width = MediaQuery.sizeOf(context).width;
    final art = (width - 96).clamp(160.0, 320.0);
    final active = online && s.hasTrack;
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              children: [
                SizedBox.square(
                  dimension: art,
                  child: SpyArt(
                    palette: p,
                    url: s.cover,
                    label: s.title,
                    radius: 28,
                  ),
                ),
                const SizedBox(height: 22),
                Text(
                  s.hasTrack
                      ? s.title
                      : tr('Máy tính chưa phát bài nào', 'Nothing is playing'),
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 21,
                    height: 1.25,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                if (s.artist.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    s.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16, color: p.textSecondary),
                  ),
                ],
                const SizedBox(height: 14),
                if (s.live)
                  Text(
                    tr('Đang phát trực tiếp', 'Live'),
                    style: TextStyle(fontSize: 14, color: p.textSecondary),
                  )
                else
                  _SeekBar(client: c, palette: p, enabled: active, tr: tr),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      tooltip: tr('Trộn bài', 'Shuffle'),
                      isSelected: s.shuffle,
                      onPressed: online ? c.toggleShuffle : null,
                      color: s.shuffle ? p.accent : p.textMuted,
                      icon: const Icon(Icons.shuffle_rounded),
                    ),
                    IconButton(
                      tooltip: tr('Bài trước', 'Previous'),
                      onPressed: active ? c.previous : null,
                      color: p.textPrimary,
                      iconSize: 34,
                      icon: const Icon(Icons.skip_previous_rounded),
                    ),
                    IconButton.filled(
                      tooltip: s.playing
                          ? tr('Tạm dừng', 'Pause')
                          : tr('Phát', 'Play'),
                      onPressed: active ? c.togglePlay : null,
                      iconSize: 40,
                      style: IconButton.styleFrom(
                        backgroundColor: p.accent,
                        foregroundColor: p.onAccent,
                        fixedSize: const Size.square(72),
                      ),
                      icon: s.loading
                          ? SizedBox.square(
                              dimension: 28,
                              child: CircularProgressIndicator(
                                strokeWidth: 3,
                                color: p.onAccent,
                              ),
                            )
                          : Icon(
                              s.playing
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                            ),
                    ),
                    IconButton(
                      tooltip: tr('Bài tiếp', 'Next'),
                      onPressed: active ? c.next : null,
                      color: p.textPrimary,
                      iconSize: 34,
                      icon: const Icon(Icons.skip_next_rounded),
                    ),
                    IconButton(
                      tooltip: tr('Lặp lại', 'Repeat'),
                      isSelected: s.repeat != 'off',
                      onPressed: online ? c.cycleRepeat : null,
                      color: s.repeat != 'off' ? p.accent : p.textMuted,
                      icon: Icon(
                        s.repeat == 'one'
                            ? Icons.repeat_one_rounded
                            : Icons.repeat_rounded,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(Icons.volume_down_rounded, color: p.textMuted),
                    Expanded(
                      child: Slider(
                        value: s.volume,
                        label: tr('Âm lượng', 'Volume'),
                        activeColor: p.textPrimary,
                        inactiveColor: p.surfaceElevated,
                        onChanged: online ? c.setVolume : null,
                      ),
                    ),
                    Icon(Icons.volume_up_rounded, color: p.textMuted),
                  ],
                ),
                const SizedBox(height: 12),
                if (c.queue.isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      tr('Hàng chờ', 'Queue'),
                      style: spyDisplayStyle(p, size: 22),
                    ),
                  ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.only(
            bottom: 24 + MediaQuery.paddingOf(context).bottom,
          ),
          sliver: SliverReorderableList(
            itemCount: c.queue.length,
            onReorderItem: online ? c.move : (_, _) {},
            itemBuilder: (context, i) => _QueueRow(
              key: ValueKey('${c.queue[i].id}#${_occurrence(i)}'),
              client: c,
              palette: p,
              index: i,
              online: online,
              tr: tr,
            ),
          ),
        ),
      ],
    );
  }

  /// Một bài có thể nằm hai lần trong hàng chờ mà khóa thì phải khác nhau.
  int _occurrence(int index) {
    final id = client.queue[index].id;
    var count = 0;
    for (var i = 0; i < index; i++) {
      if (client.queue[i].id == id) count++;
    }
    return count;
  }
}

class _QueueRow extends StatelessWidget {
  const _QueueRow({
    super.key,
    required this.client,
    required this.palette,
    required this.index,
    required this.online,
    required this.tr,
  });

  final RemoteClient client;
  final SpyPalette palette;
  final int index;
  final bool online;
  final _Tr tr;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final track = client.queue[index];
    final current =
        client.playback.hasTrack &&
        client.queueStart + index == client.playback.queueIndex;
    return Material(
      color: p.canvas,
      child: InkWell(
        onTap: online ? () => client.jumpTo(index) : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 6, 8, 6),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 48,
                child: SpyArt(
                  palette: p,
                  url: track.cover,
                  label: track.title,
                  radius: 12,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: current ? p.accent : p.textPrimary,
                      ),
                    ),
                    Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: p.textSecondary),
                    ),
                  ],
                ),
              ),
              if (!current)
                IconButton(
                  tooltip: tr('Xóa khỏi hàng chờ', 'Remove from queue'),
                  onPressed: online ? () => client.removeAt(index) : null,
                  color: p.textMuted,
                  icon: const Icon(Icons.close_rounded),
                ),
              ReorderableDragStartListener(
                index: index,
                enabled: online,
                child: SizedBox.square(
                  dimension: 44,
                  child: Icon(Icons.drag_handle_rounded, color: p.textMuted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Thanh thời gian tự chạy giữa hai lần máy tính gửi vị trí.
class _SeekBar extends StatefulWidget {
  const _SeekBar({
    required this.client,
    required this.palette,
    required this.enabled,
    required this.tr,
  });

  final RemoteClient client;
  final SpyPalette palette;
  final bool enabled;
  final _Tr tr;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  Timer? _timer;
  double? _dragging;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_SeekBar old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final running = widget.enabled && widget.client.playback.playing;
    if (!running) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer.periodic(
        const Duration(milliseconds: 250),
        (_) => setState(() {}),
      );
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  static String _clock(double seconds) {
    final s = seconds.floor();
    final rest = (s % 60).toString().padLeft(2, '0');
    final minutes = s ~/ 60;
    if (minutes < 60) return '$minutes:$rest';
    return '${minutes ~/ 60}:${(minutes % 60).toString().padLeft(2, '0')}:$rest';
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final total = widget.client.playback.duration.toDouble();
    final now = _dragging ?? widget.client.position;
    final time = TextStyle(
      fontSize: 13,
      color: p.textSecondary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Column(
      children: [
        Slider(
          value: total > 0 ? now.clamp(0, total) : 0,
          max: total > 0 ? total : 1,
          label: widget.tr('Vị trí', 'Position'),
          activeColor: p.accent,
          inactiveColor: p.surfaceElevated,
          onChanged: widget.enabled && total > 0
              ? (v) => setState(() => _dragging = v)
              : null,
          onChangeEnd: (v) {
            _dragging = null;
            widget.client.seek(v);
          },
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(_clock(now), style: time),
              Text(total > 0 ? _clock(total) : '--:--', style: time),
            ],
          ),
        ),
      ],
    );
  }
}
