import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:spytify_ferrum/services/remote/remote_models.dart';
import 'package:spytify_ferrum/services/remote/remote_wire.dart';

/// Phần của trình phát mà Remote được phép đụng tới.
abstract interface class RemotePlayer {
  Listenable get changes;
  RemotePlayback get playback;

  /// Trả về cùng một đối tượng khi hàng chờ không đổi.
  List<Object> get queue;
  RemoteTrack describe(Object track);

  /// Đọc lại trạng thái khi cửa sổ đang ẩn và app không tự cập nhật.
  Future<void> refresh();

  Future<void> setPlaying(bool playing);
  Future<void> next();
  Future<void> previous();
  Future<void> seek(int seconds);
  Future<void> setVolume(double volume);
  Future<void> toggleShuffle();
  Future<void> cycleRepeat();
  Future<void> playQueueIndex(int index);
  Future<void> removeFromQueue(int index);
  Future<void> moveInQueue(int from, int to);
}

class PairedRemoteDevice {
  PairedRemoteDevice({
    required this.id,
    required this.name,
    required this.key,
    this.connected = false,
  });

  final String id;
  final String name;
  final Uint8List key;
  bool connected;
}

class _Session {
  _Session(this.deviceId, this.channel);

  final String deviceId;
  final RemoteSecureChannel channel;
}

/// Chạy trên máy tính: nhận điện thoại đã ghép đôi, gửi trạng thái và thực hiện
/// lệnh. Thiết bị chưa ghép đôi chỉ hỏi được tên máy.
class RemoteHost extends ChangeNotifier {
  RemoteHost({
    required this.player,
    required this.store,
    String? name,
    this.port = kRemotePort,
    this.codeLifetime = const Duration(minutes: 5),
  }) : name = cleanRemoteName(name ?? Platform.localHostname, 'Spytify');

  static const _storeKey = 'spytify_remote_host';
  static const _maxPending = 12;
  static const _maxPendingPerPeer = 4;
  static const _maxWrongCodes = 5;
  static const _handshakeStep = Duration(seconds: 20);

  /// Số bài gửi sang điện thoại quanh bài đang phát.
  static const queueWindow = 300;
  static const _queueBehind = 50;

  final RemotePlayer player;
  final RemoteStore store;
  final String name;
  final int port;
  final Duration codeLifetime;

  final List<PairedRemoteDevice> devices = [];
  final Set<_Session> _sessions = {};
  final Map<RemoteFrameSocket, String> _pending = {};
  ServerSocket? _server;
  String _id = '';
  bool _loaded = false;
  bool _enabled = false;
  bool _disposed = false;

  String? _code;
  Uint8List _codeSalt = Uint8List(0);
  Future<Uint8List>? _codeKey;
  Timer? _codeTimer;
  int _wrongCodes = 0;
  bool pairingLocked = false;
  List<String> addresses = const [];

  Timer? _tick;
  Timer? _flush;
  bool _listening = false;
  RemotePlayback? _lastSent;
  final Stopwatch _sinceSent = Stopwatch();
  List<Object>? _lastQueue;
  int _queueStart = 0;
  int _queueLength = 0;

  bool get running => _server != null;
  int get boundPort => _server?.port ?? 0;
  String? get pairingCode => _code;
  int get connectedCount => _sessions.length;

  Future<void> _load() async {
    if (_loaded) return;
    final data = await store.load(_storeKey);
    if (_loaded) return;
    _loaded = true;
    _enabled = data['enabled'] == true;
    _id = data['id'] as String? ?? '';
    for (final raw in data['devices'] as List? ?? const []) {
      try {
        final d = raw as Map<String, Object?>;
        devices.add(
          PairedRemoteDevice(
            id: d['id']! as String,
            name: cleanRemoteName(d['name'], '?'),
            key: base64.decode(d['key']! as String),
          ),
        );
      } catch (_) {}
    }
    if (_id.isEmpty) {
      _id = remoteRandomId();
      await _save();
    }
  }

  Future<void> _save() => store.save(_storeKey, {
    'id': _id,
    'enabled': _enabled,
    'devices': [
      for (final d in devices)
        {'id': d.id, 'name': d.name, 'key': base64.encode(d.key)},
    ],
  });

  /// Bật lại khi mở app nếu lần trước đang bật và đã có điện thoại ghép đôi.
  Future<void> restore() async {
    await _load();
    if (_enabled && devices.isNotEmpty) await start();
  }

  Future<void> start() async {
    await _load();
    if (_server != null || _disposed) return;
    ServerSocket server;
    try {
      server = await ServerSocket.bind(InternetAddress.anyIPv4, port);
    } on SocketException {
      server = await ServerSocket.bind(InternetAddress.anyIPv4, 0);
    }
    if (_disposed || _server != null) {
      await server.close();
      return;
    }
    _server = server;
    server.listen(_accept, onError: (Object _) {});
    try {
      addresses = [for (final a in await localRemoteAddresses()) a.address];
    } catch (_) {
      addresses = const [];
    }
    if (!_enabled) {
      _enabled = true;
      await _save();
    }
    _notify();
  }

  Future<void> stop() async {
    _enabled = false;
    await _shutdown();
    if (_loaded) await _save();
    _notify();
  }

  Future<void> _shutdown() async {
    cancelPairing();
    final server = _server;
    _server = null;
    for (final s in _sessions.toList()) {
      s.channel.close();
    }
    for (final p in _pending.keys.toList()) {
      p.close();
    }
    await server?.close();
  }

  /// Tạo mã mới, dùng được một lần và chỉ trong [codeLifetime].
  void beginPairing() {
    if (!running) return;
    final code = _code = generateRemoteCode();
    _codeSalt = remoteRandomBytes(16);
    _codeKey = stretchRemoteCode(code, _codeSalt);
    _wrongCodes = 0;
    pairingLocked = false;
    _codeTimer?.cancel();
    _codeTimer = Timer(codeLifetime, cancelPairing);
    _notify();
  }

  void cancelPairing() {
    if (_code == null) return;
    _code = null;
    _codeKey = null;
    _codeTimer?.cancel();
    _notify();
  }

  Future<void> forget(String deviceId) async {
    devices.removeWhere((d) => d.id == deviceId);
    for (final s in _sessions.where((s) => s.deviceId == deviceId).toList()) {
      unawaited(s.channel.sendAndClose({'t': 'bye'}));
    }
    await _save();
    _notify();
  }

  Future<void> _accept(Socket socket) async {
    final peer = socket.remoteAddress;
    if (!isPrivateRemoteAddress(peer) ||
        _pending.length >= _maxPending ||
        _pending.values.where((a) => a == peer.address).length >=
            _maxPendingPerPeer) {
      socket.destroy();
      return;
    }
    final frames = RemoteFrameSocket(socket);
    _pending[frames] = peer.address;
    // Chặn cả trường hợp bên kia nhỏ giọt từng khung để giữ chỗ.
    final deadline = Timer(_handshakeStep * 2, frames.close);
    _Session? session;
    try {
      session = await _handshake(frames);
    } on RemoteException catch (e) {
      frames.writeJson({'t': 'error', 'code': e.code});
      await frames.flushAndClose();
    } catch (_) {
      frames.close();
    } finally {
      deadline.cancel();
      _pending.remove(frames);
    }
    if (session != null) await _serve(session);
  }

  Future<_Session?> _handshake(RemoteFrameSocket frames) async {
    final hello = await frames.readJson(_handshakeStep);
    final h = hello.json;
    if (h['t'] == 'who') {
      frames.writeJson({
        't': 'me',
        'v': kRemoteProtocolVersion,
        'id': _id,
        'name': name,
      });
      await frames.flushAndClose();
      return null;
    }
    if (h['v'] != kRemoteProtocolVersion) {
      throw const RemoteException('version');
    }
    final deviceId = h['id'];
    if (deviceId is! String || deviceId.isEmpty || deviceId.length > 64) {
      throw const RemoteException('protocol');
    }

    final pairing = h['t'] == 'pair';
    final code = _code;
    final Future<List<int>> secret;
    if (pairing) {
      final key = _codeKey;
      if (code == null || key == null) {
        throw const RemoteException('pairing_closed');
      }
      secret = key;
    } else if (h['t'] == 'hello') {
      final known = devices.where((d) => d.id == deviceId).firstOrNull;
      if (known == null) throw const RemoteException('unpaired');
      secret = Future.value(known.key);
    } else {
      throw const RemoteException('protocol');
    }

    final ephemeral = await RemoteEphemeralKey.create();
    final shared = await ephemeral.sharedWith(h['pk']);
    final answer = frames.writeJson({
      't': h['t'],
      'v': kRemoteProtocolVersion,
      'id': _id,
      'name': name,
      'pk': ephemeral.publicKey,
      if (pairing) 'salt': base64.encode(_codeSalt),
    });
    final keys = await RemoteHandshakeKeys.derive(
      shared: shared,
      secret: await secret,
      clientHello: hello.text,
      hostHello: answer,
    );
    final expected = await keys.clientProof();
    final proof = await frames.readJson(_handshakeStep);
    final proven = RemoteHandshakeKeys.matches(expected, proof.json['mac']);

    if (pairing) {
      // Mã có thể đã hết hạn hoặc bị máy khác dùng trong lúc chờ.
      if (_code == null || _code != code) {
        throw const RemoteException('pairing_closed');
      }
      if (!proven) {
        if (++_wrongCodes >= _maxWrongCodes) {
          pairingLocked = true;
          cancelPairing();
        }
        throw const RemoteException('bad_code');
      }
      cancelPairing();
      devices
        ..removeWhere((d) => d.id == deviceId)
        ..add(
          PairedRemoteDevice(
            id: deviceId,
            name: cleanRemoteName(h['name'], 'Điện thoại'),
            key: Uint8List.fromList(keys.deviceKey),
          ),
        );
      await _save();
    } else if (!proven || !devices.any((d) => d.id == deviceId)) {
      throw const RemoteException('unpaired');
    }
    if (!running) throw const RemoteException('closed');

    frames.writeJson({'t': 'proof', 'mac': await keys.hostProof()});
    return _Session(
      deviceId,
      RemoteSecureChannel(
        frames,
        sendKey: keys.hostToClient,
        receiveKey: keys.clientToHost,
      ),
    );
  }

  Future<void> _serve(_Session session) async {
    // Điện thoại nối lại trước khi kết nối cũ kịp báo đứt.
    for (final old
        in _sessions.where((s) => s.deviceId == session.deviceId).toList()) {
      old.channel.close();
      _sessions.remove(old);
    }
    _sessions.add(session);
    _markConnected();
    _startUpdates();
    _sendQueue(only: session);
    _sendPlayback(only: session);
    try {
      while (true) {
        final message = await session.channel.receive();
        if (message['t'] != 'cmd') continue;
        final done = _run(message)
            // Một lệnh hỏng không được làm rớt kết nối.
            .catchError((Object _) {})
            .whenComplete(_scheduleFlush);
        // Sửa hàng chờ phải lần lượt vì lệnh sau dựa vào vị trí của lệnh trước.
        // Lệnh khác thì không chờ: mở một bài có thể mất vài giây tải.
        if (message['a'] == 'remove' || message['a'] == 'move') await done;
      }
    } catch (_) {
    } finally {
      session.channel.close();
      _sessions.remove(session);
      if (_sessions.isEmpty) _stopUpdates();
      _markConnected();
    }
  }

  void _markConnected() {
    for (final d in devices) {
      d.connected = _sessions.any((s) => s.deviceId == d.id);
    }
    _notify();
  }

  Future<void> _run(Map<String, Object?> m) async {
    final value = m['v'];
    switch (m['a']) {
      case 'play':
        await player.setPlaying(true);
      case 'pause':
        await player.setPlaying(false);
      case 'next':
        await player.next();
      case 'prev':
        await player.previous();
      case 'seek' when value is num && value.isFinite:
        final duration = player.playback.duration;
        if (duration > 0) {
          await player.seek(value.clamp(0, duration).round());
        }
      case 'volume' when value is num && value.isFinite:
        await player.setVolume(value.toDouble().clamp(0.0, 1.0));
      case 'shuffle':
        await player.toggleShuffle();
      case 'repeat':
        await player.cycleRepeat();
      case 'jump':
        final index = _checkedIndex(m);
        if (index != null) await player.playQueueIndex(index);
      case 'remove':
        final index = _checkedIndex(m);
        if (index != null) await player.removeFromQueue(index);
      case 'move':
        final index = _checkedIndex(m);
        final to = m['to'];
        if (index != null && to is int && to >= 0 && to < player.queue.length) {
          await player.moveInQueue(index, to);
        }
    }
  }

  /// Hàng chờ có thể đã đổi từ lúc điện thoại vẽ ra, nên lệnh phải kèm mã bài.
  /// Không khớp thì bỏ lệnh và gửi lại hàng chờ mới.
  int? _checkedIndex(Map<String, Object?> m) {
    final index = m['i'];
    final queue = player.queue;
    if (index is int &&
        index >= 0 &&
        index < queue.length &&
        player.describe(queue[index]).id == m['id']) {
      return index;
    }
    _lastQueue = null;
    return null;
  }

  void _startUpdates() {
    if (_listening) return;
    _listening = true;
    player.changes.addListener(_scheduleFlush);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) async {
      await player.refresh();
      _scheduleFlush();
    });
  }

  void _stopUpdates() {
    if (!_listening) return;
    _listening = false;
    player.changes.removeListener(_scheduleFlush);
    _tick?.cancel();
    _flush?.cancel();
    _flush = null;
    _lastSent = null;
    _lastQueue = null;
  }

  /// Trình phát báo thay đổi tới 60 lần mỗi giây, gộp lại còn tối đa 12.
  void _scheduleFlush() {
    if (!_listening) return;
    _flush ??= Timer(const Duration(milliseconds: 80), () {
      _flush = null;
      if (!_listening) return;
      if (_queueChanged()) _sendQueue();
      if (_playbackChanged()) _sendPlayback();
    });
  }

  bool _playbackChanged() {
    final last = _lastSent;
    if (last == null) return true;
    final now = player.playback;
    if (!now.sameExceptPosition(last)) return true;
    final elapsed = _sinceSent.elapsedMilliseconds / 1000;
    final expected = last.position + (last.playing ? elapsed : 0);
    return (now.position - expected).abs() > 1 || (last.playing && elapsed > 5);
  }

  void _sendPlayback({_Session? only}) {
    final now = player.playback;
    final message = {'t': 'state', ...now.toJson()};
    if (only == null) {
      _lastSent = now;
      _sinceSent
        ..reset()
        ..start();
    }
    _broadcast(message, only);
  }

  bool _queueChanged() {
    final queue = player.queue;
    if (!identical(queue, _lastQueue)) return true;
    final index = player.playback.queueIndex;
    final end = _queueStart + _queueLength;
    return index < _queueStart || (index >= end - 10 && end < queue.length);
  }

  void _sendQueue({_Session? only}) {
    final queue = player.queue;
    if (only == null || _lastQueue == null) {
      final index = player.playback.queueIndex;
      _lastQueue = queue;
      _queueStart = index < queue.length && index > _queueBehind
          ? index - _queueBehind
          : 0;
      _queueLength = (queue.length - _queueStart).clamp(0, queueWindow);
    }
    // Hàng chờ có thể vừa ngắn đi sau lần gửi trước.
    final tracks = queue.skip(_queueStart).take(queueWindow);
    _broadcast({
      't': 'queue',
      'start': _queueStart,
      'total': queue.length,
      'items': [for (final t in tracks) player.describe(t).toJson()],
    }, only);
  }

  void _broadcast(Map<String, Object?> message, _Session? only) {
    for (final s in only == null ? _sessions.toList() : [only]) {
      unawaited(s.channel.send(message));
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopUpdates();
    _codeTimer?.cancel();
    unawaited(_shutdown());
    super.dispose();
  }
}
