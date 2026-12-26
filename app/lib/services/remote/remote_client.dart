import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:spytify_ferrum/services/remote/remote_models.dart';
import 'package:spytify_ferrum/services/remote/remote_wire.dart';

/// Một máy tính đang bật Remote trong mạng.
@immutable
class RemoteHostInfo {
  const RemoteHostInfo({
    required this.id,
    required this.name,
    required this.address,
    this.port = kRemotePort,
  });

  final String id;
  final String name;
  final String address;
  final int port;
}

class _PairedHost {
  _PairedHost(this.info, this.key);

  RemoteHostInfo info;
  final Uint8List key;
}

enum RemoteLink {
  /// Chưa chọn máy tính nào.
  idle,
  connecting,
  connected,

  /// Đang tự nối lại sau khi mất kết nối.
  lost,

  /// Máy tính không còn nhận điện thoại này, cần ghép đôi lại.
  unpaired,
}

/// Chạy trên điện thoại: tìm máy tính, ghép đôi, nhận trạng thái và gửi lệnh.
class RemoteClient extends ChangeNotifier {
  RemoteClient({required this.store, required this.deviceName});

  static const _storeKey = 'spytify_remote_client';
  static const _connectTimeout = Duration(seconds: 3);
  // Dài hơn một giây để gói tin đầu bị rơi còn kịp gửi lại.
  static const _probeTimeout = Duration(milliseconds: 1500);
  static const _probesAtOnce = 64;
  static const _replyTimeout = Duration(seconds: 10);

  final RemoteStore store;
  final String deviceName;

  String _id = '';
  bool _loaded = false;
  bool _disposed = false;
  final Map<String, _PairedHost> _paired = {};

  RemoteLink link = RemoteLink.idle;
  RemoteHostInfo? current;
  bool searching = false;
  List<RemoteHostInfo> found = const [];

  RemotePlayback playback = const RemotePlayback();
  final Stopwatch _sinceState = Stopwatch();
  List<RemoteTrack> queue = const [];
  int queueStart = 0;
  int queueTotal = 0;

  RemoteSecureChannel? _channel;
  int _attempt = 0;
  Timer? _retry;
  int _retries = 0;
  Timer? _volumeTimer;
  double? _pendingVolume;

  bool isPaired(String hostId) => _paired.containsKey(hostId);
  List<RemoteHostInfo> get pairedHosts => [
    for (final h in _paired.values) h.info,
  ];

  /// Vị trí phát ước lượng, để thanh thời gian chạy mượt giữa hai lần cập nhật.
  double get position {
    final p = playback;
    final now = p.playing && !p.loading
        ? p.position + _sinceState.elapsedMilliseconds / 1000
        : p.position;
    return p.duration > 0 ? now.clamp(0, p.duration.toDouble()) : now;
  }

  Future<void> load() async {
    if (_loaded) return;
    final data = await store.load(_storeKey);
    if (_loaded) return;
    _loaded = true;
    _id = data['id'] as String? ?? '';
    for (final raw in data['hosts'] as List? ?? const []) {
      try {
        final h = raw as Map<String, Object?>;
        final info = RemoteHostInfo(
          id: h['id']! as String,
          name: cleanRemoteName(h['name'], 'Spytify'),
          address: h['address']! as String,
          port: h['port']! as int,
        );
        _paired[info.id] = _PairedHost(
          info,
          base64.decode(h['key']! as String),
        );
      } catch (_) {}
    }
    if (_id.isEmpty) {
      _id = remoteRandomId();
      await _save();
    }
    _notify();
  }

  Future<void> _save() => store.save(_storeKey, {
    'id': _id,
    'hosts': [
      for (final h in _paired.values)
        {
          'id': h.info.id,
          'name': h.info.name,
          'address': h.info.address,
          'port': h.info.port,
          'key': base64.encode(h.key),
        },
    ],
  });

  // ---- Tìm máy tính ----

  /// Hỏi lần lượt các địa chỉ trong mạng Wi-Fi. Không dùng multicast vì iOS đòi
  /// quyền riêng mà bản cài bằng dây không có.
  Future<void> discover() async {
    if (searching) return;
    searching = true;
    found = const [];
    _notify();
    try {
      await _scan((info) {
        found = [...found.where((h) => h.id != info.id), info];
        _notify();
        return false;
      });
    } finally {
      searching = false;
      _notify();
    }
  }

  /// Gọi [onFound] cho từng máy trả lời, dừng khi nó trả về `true`.
  Future<void> _scan(bool Function(RemoteHostInfo) onFound) async {
    final List<InternetAddress> own;
    try {
      own = await localRemoteAddresses();
    } catch (_) {
      return;
    }
    final targets = <String>{};
    for (final address in own.take(3)) {
      final prefix = address.address.substring(
        0,
        address.address.lastIndexOf('.') + 1,
      );
      for (var i = 1; i < 255; i++) {
        targets.add('$prefix$i');
      }
    }
    final pending = targets.iterator;
    var stop = false;
    Future<void> worker() async {
      while (!stop && !_disposed && pending.moveNext()) {
        final info = await probe(pending.current, timeout: _probeTimeout);
        if (info != null && !stop) stop = onFound(info);
      }
    }

    await Future.wait([for (var i = 0; i < _probesAtOnce; i++) worker()]);
  }

  /// Hỏi tên máy tại [address]. Trả về null khi ở đó không có Spytify.
  Future<RemoteHostInfo?> probe(
    String address, {
    int port = kRemotePort,
    Duration timeout = _connectTimeout,
  }) async {
    RemoteFrameSocket? frames;
    try {
      frames = RemoteFrameSocket(
        await Socket.connect(address, port, timeout: timeout),
      );
      frames.writeJson({'t': 'who', 'v': kRemoteProtocolVersion});
      final me = (await frames.readJson(const Duration(seconds: 2))).json;
      final id = me['id'];
      if (me['t'] != 'me' || id is! String || id.isEmpty) return null;
      return RemoteHostInfo(
        id: id,
        name: cleanRemoteName(me['name'], address),
        address: address,
        port: port,
      );
    } catch (_) {
      return null;
    } finally {
      frames?.close();
    }
  }

  /// Nhận `192.168.1.5` hoặc `192.168.1.5:17890`.
  static ({String address, int port})? parseAddress(String raw) {
    final match = RegExp(r'^(\d{1,3}(?:\.\d{1,3}){3})(?::(\d{1,5}))?$')
        .firstMatch(raw.trim());
    if (match == null) return null;
    final address = InternetAddress.tryParse(match[1]!);
    final port = int.parse(match[2] ?? '$kRemotePort');
    if (address == null || !isPrivateRemoteAddress(address)) return null;
    if (port < 1 || port > 65535) return null;
    return (address: match[1]!, port: port);
  }

  // ---- Kết nối ----

  /// Ghép đôi bằng mã đang hiện trên máy tính. Ném [RemoteException] khi lỗi.
  Future<void> pair(RemoteHostInfo host, String code) async {
    await load();
    final attempt = _begin(host);
    try {
      final channel = await _open(host, code: normalizeRemoteCode(code));
      _adopt(channel, attempt);
    } catch (_) {
      if (attempt == _attempt) {
        link = RemoteLink.idle;
        current = null;
        _notify();
      }
      rethrow;
    }
  }

  /// Nối tới máy đã ghép đôi và tự nối lại cho tới khi gọi [disconnect].
  Future<void> connect(String hostId) async {
    await load();
    final host = _paired[hostId];
    if (host == null) return;
    await _tryConnect(host, _begin(host.info));
  }

  int _begin(RemoteHostInfo host) {
    _drop();
    if (current?.id != host.id) {
      playback = const RemotePlayback();
      queue = const [];
      queueStart = queueTotal = 0;
    }
    current = host;
    link = RemoteLink.connecting;
    _retries = 0;
    _notify();
    return _attempt;
  }

  void _drop() {
    _attempt++;
    _retry?.cancel();
    _volumeTimer?.cancel();
    _volumeTimer = null;
    _pendingVolume = null;
    _channel?.close();
    _channel = null;
  }

  void disconnect() {
    _drop();
    link = RemoteLink.idle;
    current = null;
    _notify();
  }

  /// Nối lại ngay, dùng khi người dùng mở lại app.
  void retryNow() {
    final host = _paired[current?.id];
    if (host == null || link != RemoteLink.lost) return;
    _retry?.cancel();
    _retries = 0;
    unawaited(_tryConnect(host, ++_attempt));
  }

  Future<void> _tryConnect(_PairedHost host, int attempt) async {
    try {
      RemoteSecureChannel? channel;
      try {
        channel = await _open(host.info, key: host.key);
      } on RemoteException catch (e) {
        if (e.code == 'unpaired') rethrow;
      } on SocketException catch (_) {}
      if (attempt != _attempt) {
        channel?.close();
        return;
      }
      if (channel == null) {
        // Bộ phát Wi-Fi có thể đã đổi địa chỉ của máy tính.
        RemoteHostInfo? moved;
        await _scan((info) {
          if (info.id == host.info.id) moved = info;
          return moved != null || attempt != _attempt;
        });
        if (attempt != _attempt) return;
        final info = moved;
        if (info == null) throw const RemoteException('closed');
        channel = await _open(info, key: host.key);
        host.info = info;
        if (attempt == _attempt) current = info;
        await _save();
      }
      _adopt(channel, attempt);
    } on RemoteException catch (e) {
      if (attempt == _attempt) _onLost(e.code == 'unpaired');
    } on SocketException catch (_) {
      if (attempt == _attempt) _onLost(false);
    }
  }

  Future<RemoteSecureChannel> _open(
    RemoteHostInfo host, {
    String? code,
    Uint8List? key,
  }) async {
    final pairing = code != null;
    final frames = RemoteFrameSocket(
      await Socket.connect(host.address, host.port, timeout: _connectTimeout),
    )..maxFrame = kRemoteSessionFrame;
    try {
      final ephemeral = await RemoteEphemeralKey.create();
      final hello = frames.writeJson({
        't': pairing ? 'pair' : 'hello',
        'v': kRemoteProtocolVersion,
        'id': _id,
        if (pairing) 'name': deviceName,
        'pk': ephemeral.publicKey,
      });
      final answer = await _reply(frames, pairing ? 'pair' : 'hello');
      if (answer.json['id'] != host.id) {
        throw const RemoteException('bad_peer');
      }
      final List<int> secret;
      if (pairing) {
        final salt = answer.json['salt'];
        if (salt is! String) throw const RemoteException('protocol');
        secret = await stretchRemoteCode(code, base64.decode(salt));
      } else {
        secret = key!;
      }
      final keys = await RemoteHandshakeKeys.derive(
        shared: await ephemeral.sharedWith(answer.json['pk']),
        secret: secret,
        clientHello: hello,
        hostHello: answer.text,
      );
      frames.writeJson({'t': 'proof', 'mac': await keys.clientProof()});
      final proof = await _reply(frames, 'proof');
      if (!RemoteHandshakeKeys.matches(
        await keys.hostProof(),
        proof.json['mac'],
      )) {
        throw const RemoteException('bad_peer');
      }
      if (pairing) {
        _paired[host.id] = _PairedHost(
          host,
          Uint8List.fromList(keys.deviceKey),
        );
        await _save();
      }
      return RemoteSecureChannel(
        frames,
        sendKey: keys.clientToHost,
        receiveKey: keys.hostToClient,
      );
    } on FormatException {
      frames.close();
      throw const RemoteException('protocol');
    } catch (_) {
      frames.close();
      rethrow;
    }
  }

  static Future<({String text, Map<String, Object?> json})> _reply(
    RemoteFrameSocket frames,
    String type,
  ) async {
    final reply = await frames.readJson(_replyTimeout);
    if (reply.json['t'] == type) return reply;
    final code = reply.json['code'];
    throw RemoteException(
      reply.json['t'] == 'error' && code is String ? code : 'protocol',
    );
  }

  void _adopt(RemoteSecureChannel channel, int attempt) {
    if (attempt != _attempt || _disposed) {
      channel.close();
      return;
    }
    _channel = channel;
    _retries = 0;
    link = RemoteLink.connected;
    _notify();
    unawaited(_listen(channel, attempt));
  }

  Future<void> _listen(RemoteSecureChannel channel, int attempt) async {
    var revoked = false;
    try {
      while (!revoked) {
        final m = await channel.receive();
        if (attempt != _attempt) break;
        switch (m['t']) {
          case 'state':
            _onPlayback(RemotePlayback.fromJson(m));
          case 'queue':
            queue = [
              for (final t in m['items'] as List? ?? const [])
                RemoteTrack.fromJson(t as Map<String, Object?>),
            ];
            queueStart = (m['start'] as num?)?.toInt() ?? 0;
            queueTotal = (m['total'] as num?)?.toInt() ?? queue.length;
            _notify();
          case 'bye':
            revoked = true;
        }
      }
    } catch (_) {
    } finally {
      channel.close();
      if (attempt == _attempt) _onLost(revoked);
    }
  }

  void _onPlayback(RemotePlayback next) {
    // Đang kéo âm lượng thì giữ số trên tay người dùng, không giật lùi.
    playback = _volumeTimer == null
        ? next
        : next.copyWith(volume: playback.volume);
    _sinceState
      ..reset()
      ..start();
    _notify();
  }

  void _onLost(bool unpaired) {
    _drop();
    if (_disposed) return;
    if (unpaired) {
      link = RemoteLink.unpaired;
    } else {
      link = RemoteLink.lost;
      final host = _paired[current?.id];
      if (host != null) {
        final attempt = _attempt;
        final seconds = const [1, 2, 4, 8, 15][_retries.clamp(0, 4)];
        _retries++;
        _retry = Timer(
          Duration(seconds: seconds),
          () => _tryConnect(host, attempt),
        );
      }
    }
    _notify();
  }

  Future<void> forget(String hostId) async {
    _paired.remove(hostId);
    if (current?.id == hostId) disconnect();
    await _save();
    _notify();
  }

  // ---- Lệnh ----

  void _command(String action, [Map<String, Object?> extra = const {}]) {
    final channel = _channel;
    if (channel == null || link != RemoteLink.connected) return;
    unawaited(channel.send({'t': 'cmd', 'a': action, ...extra}));
  }

  void _show(RemotePlayback next) {
    playback = next;
    _sinceState
      ..reset()
      ..start();
    _notify();
  }

  void togglePlay() {
    final play = !playback.playing;
    final at = position;
    _command(play ? 'play' : 'pause');
    _show(playback.copyWith(playing: play, position: at));
  }

  void next() => _command('next');
  void previous() => _command('prev');
  void toggleShuffle() => _command('shuffle');
  void cycleRepeat() => _command('repeat');

  void seek(double seconds) {
    _command('seek', {'v': seconds.round()});
    _show(playback.copyWith(position: seconds));
  }

  /// Kéo thanh trượt sinh rất nhiều giá trị, chỉ gửi tối đa 12 lần mỗi giây.
  void setVolume(double volume) {
    final v = volume.clamp(0.0, 1.0);
    playback = playback.copyWith(volume: v, position: position);
    _sinceState
      ..reset()
      ..start();
    _notify();
    if (_volumeTimer != null) {
      _pendingVolume = v;
      return;
    }
    _command('volume', {'v': v});
    _volumeTimer = Timer(const Duration(milliseconds: 80), () {
      _volumeTimer = null;
      final pending = _pendingVolume;
      _pendingVolume = null;
      if (pending != null) setVolume(pending);
    });
  }

  /// [index] là vị trí trong [queue], máy tính dùng vị trí trong cả hàng chờ.
  void jumpTo(int index) => _command('jump', _target(index));

  void removeAt(int index) {
    _command('remove', _target(index));
    queue = [...queue]..removeAt(index);
    queueTotal--;
    _shiftCurrent(removed: queueStart + index);
    _notify();
  }

  void move(int from, int to) {
    if (from == to) return;
    _command('move', {..._target(from), 'to': queueStart + to});
    final updated = [...queue];
    final track = updated.removeAt(from);
    queue = updated..insert(to, track);
    _shiftCurrent(removed: queueStart + from, inserted: queueStart + to);
    _notify();
  }

  void _shiftCurrent({required int removed, int? inserted}) {
    var index = playback.queueIndex;
    if (removed == index) {
      index = inserted ?? index;
    } else {
      if (removed < index) index--;
      if (inserted != null && inserted <= index) index++;
    }
    playback = playback.copyWith(queueIndex: index, position: position);
    _sinceState
      ..reset()
      ..start();
  }

  Map<String, Object?> _target(int index) => {
    'i': queueStart + index,
    'id': queue[index].id,
  };

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _drop();
    super.dispose();
  }
}
