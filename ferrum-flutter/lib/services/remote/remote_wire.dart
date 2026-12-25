import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

/// Giao thức Remote giữa điện thoại và máy tính trong cùng mạng Wi-Fi.
///
/// Mỗi khung gồm 4 byte độ dài rồi tới nội dung. Hai bên bắt tay bằng X25519,
/// trộn thêm mã ghép đôi (lần đầu) hoặc khóa riêng của thiết bị (các lần sau),
/// và chứng minh mình biết bí mật đó trước khi trao đổi bất cứ lệnh nào. Sau đó
/// mọi khung đều được mã hóa, nên người khác trong mạng không đọc hay chèn lệnh
/// được.
const int kRemoteProtocolVersion = 1;
const int kRemotePort = 17890;

/// Trước khi xác thực chỉ nhận khung nhỏ, để kẻ lạ không làm đầy bộ nhớ.
const int kRemoteHandshakeFrame = 4 * 1024;
const int kRemoteSessionFrame = 1024 * 1024;

const Duration kRemotePingEvery = Duration(seconds: 4);
const Duration kRemoteSilenceLimit = Duration(seconds: 13);

class RemoteException implements Exception {
  const RemoteException(this.code);

  /// `closed`, `timeout`, `unpaired`, `pairing_closed`, `bad_code`,
  /// `bad_peer`, `version` hoặc `protocol`.
  final String code;

  @override
  String toString() => 'RemoteException($code)';
}

/// Bỏ các ký tự dễ nhầm như 0 và O, 1 và I.
const String kRemoteCodeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const int kRemoteCodeLength = 8;

final math.Random _random = math.Random.secure();

Uint8List remoteRandomBytes(int length) =>
    Uint8List.fromList(List<int>.generate(length, (_) => _random.nextInt(256)));

String remoteRandomId() => base64Url.encode(remoteRandomBytes(12));

String generateRemoteCode() => List.generate(
  kRemoteCodeLength,
  (_) => kRemoteCodeAlphabet[_random.nextInt(kRemoteCodeAlphabet.length)],
).join();

/// Chấp nhận chữ thường, dấu cách và dấu gạch khi người dùng gõ mã.
String normalizeRemoteCode(String raw) =>
    raw.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');

String formatRemoteCode(String code) => code.length == kRemoteCodeLength
    ? '${code.substring(0, 4)}-${code.substring(4)}'
    : code;

/// Kéo giãn mã ghép đôi để việc dò mã ngoại tuyến không kịp trong lúc mã còn
/// hạn. Chạy ở isolate riêng vì tốn khoảng một giây.
Future<Uint8List> stretchRemoteCode(String code, List<int> salt) {
  final saltCopy = List<int>.of(salt);
  return Isolate.run(() async {
    final key = await DartPbkdf2(
      macAlgorithm: const DartHmac(DartSha256()),
      iterations: 60000,
      bits: 256,
    ).deriveKey(secretKey: SecretKey(utf8.encode(code)), nonce: saltCopy);
    return Uint8List.fromList(await key.extractBytes());
  });
}

/// Đọc và ghi khung có độ dài trên một [Socket].
class RemoteFrameSocket {
  RemoteFrameSocket(this._socket) {
    _socket.setOption(SocketOption.tcpNoDelay, true);
    _subscription = _socket.listen(
      _onData,
      onError: (Object _) => close(),
      onDone: close,
    );
    unawaited(_socket.done.then<void>((_) {}, onError: (Object _) => close()));
  }

  final Socket _socket;
  late final StreamSubscription<Uint8List> _subscription;
  final Queue<Uint8List> _frames = Queue();
  Uint8List _buffer = Uint8List(0);
  Completer<Uint8List>? _waiting;
  bool _closed = false;
  int maxFrame = kRemoteHandshakeFrame;

  bool get isClosed => _closed;

  void _onData(Uint8List data) {
    if (_closed) return;
    final joined = BytesBuilder(copy: false)
      ..add(_buffer)
      ..add(data);
    var rest = joined.takeBytes();
    while (rest.length >= 4) {
      final length = ByteData.sublistView(rest).getUint32(0);
      if (length > maxFrame) {
        close();
        return;
      }
      if (rest.length < 4 + length) break;
      _deliver(Uint8List.fromList(Uint8List.sublistView(rest, 4, 4 + length)));
      if (_closed) return;
      rest = Uint8List.sublistView(rest, 4 + length);
    }
    _buffer = Uint8List.fromList(rest);
  }

  void _deliver(Uint8List frame) {
    final waiting = _waiting;
    if (waiting != null) {
      _waiting = null;
      waiting.complete(frame);
      return;
    }
    _frames.add(frame);
    // Bên kia gửi nhanh hơn mức xử lý thì ngừng đọc cho tới khi vơi bớt.
    if (_frames.length > 256) {
      close();
    } else if (_frames.length >= 32 && !_subscription.isPaused) {
      _subscription.pause();
    }
  }

  Future<Uint8List> read(Duration timeout) {
    if (_frames.isNotEmpty) {
      final frame = _frames.removeFirst();
      if (_frames.length < 8 && _subscription.isPaused) _subscription.resume();
      return Future.value(frame);
    }
    if (_closed) return Future.error(const RemoteException('closed'));
    final waiting = _waiting = Completer<Uint8List>();
    return waiting.future.timeout(
      timeout,
      onTimeout: () {
        if (identical(_waiting, waiting)) _waiting = null;
        throw const RemoteException('timeout');
      },
    );
  }

  void write(List<int> payload) {
    if (_closed) return;
    final header = ByteData(4)..setUint32(0, payload.length);
    try {
      _socket.add(
        (BytesBuilder(copy: false)
              ..add(header.buffer.asUint8List())
              ..add(payload))
            .takeBytes(),
      );
    } catch (_) {
      close();
    }
  }

  String writeJson(Map<String, Object?> message) {
    final text = jsonEncode(message);
    write(utf8.encode(text));
    return text;
  }

  Future<({String text, Map<String, Object?> json})> readJson(
    Duration timeout,
  ) async {
    final frame = await read(timeout);
    try {
      final text = utf8.decode(frame);
      return (text: text, json: jsonDecode(text) as Map<String, Object?>);
    } catch (_) {
      throw const RemoteException('protocol');
    }
  }

  /// Gửi nốt phần đang chờ rồi đóng, dùng khi cần báo lỗi cho bên kia.
  Future<void> flushAndClose() async {
    try {
      await _socket.flush().timeout(const Duration(seconds: 1));
    } catch (_) {}
    close();
  }

  void close() {
    if (_closed) return;
    _closed = true;
    unawaited(_subscription.cancel());
    _socket.destroy();
    final waiting = _waiting;
    _waiting = null;
    waiting?.completeError(const RemoteException('closed'));
  }
}

/// Khóa tạm dùng cho đúng một lần bắt tay.
class RemoteEphemeralKey {
  RemoteEphemeralKey._(this._pair, this.publicKey);

  final SimpleKeyPair _pair;
  final String publicKey;

  static final DartX25519 _x25519 = DartX25519();

  static Future<RemoteEphemeralKey> create() async {
    final pair = await _x25519.newKeyPairFromSeed(remoteRandomBytes(32));
    final public = await pair.extractPublicKey();
    return RemoteEphemeralKey._(pair, base64.encode(public.bytes));
  }

  Future<List<int>> sharedWith(Object? peerPublicKey) async {
    final List<int> bytes;
    try {
      bytes = base64.decode(peerPublicKey! as String);
    } catch (_) {
      throw const RemoteException('protocol');
    }
    if (bytes.length != 32) throw const RemoteException('protocol');
    final shared = await _x25519.sharedSecretKey(
      keyPair: _pair,
      remotePublicKey: SimplePublicKey(bytes, type: KeyPairType.x25519),
    );
    return shared.extractBytes();
  }
}

/// Các khóa rút ra từ một lần bắt tay. Bản ghi [_transcript] gồm nguyên văn cả
/// hai lời chào, nên sửa bất cứ gì trên đường đi đều làm sai bằng chứng.
class RemoteHandshakeKeys {
  RemoteHandshakeKeys._(this._okm, this._transcript);

  final Uint8List _okm;
  final List<int> _transcript;

  static Future<RemoteHandshakeKeys> derive({
    required List<int> shared,
    required List<int> secret,
    required String clientHello,
    required String hostHello,
  }) async {
    final transcript = const DartSha256().hashSync(
      utf8.encode(jsonEncode([clientHello, hostHello])),
    );
    final okm =
        await DartHkdf(
          hmac: const DartHmac(DartSha256()),
          outputLength: 160,
        ).deriveKey(
          secretKey: SecretKey([...shared, ...secret]),
          nonce: transcript.bytes,
          info: utf8.encode('spytify-remote-v$kRemoteProtocolVersion'),
        );
    return RemoteHandshakeKeys._(
      Uint8List.fromList(await okm.extractBytes()),
      transcript.bytes,
    );
  }

  Uint8List _slice(int index) =>
      Uint8List.sublistView(_okm, index * 32, (index + 1) * 32);

  Future<List<int>> _proof(int index) async => (await const DartHmac(
    DartSha256(),
  ).calculateMac(_transcript, secretKey: SecretKey(_slice(index)))).bytes;

  Future<String> clientProof() async => base64.encode(await _proof(0));
  Future<String> hostProof() async => base64.encode(await _proof(1));

  Uint8List get clientToHost => _slice(2);
  Uint8List get hostToClient => _slice(3);

  /// Khóa lâu dài cấp cho thiết bị vừa ghép đôi.
  Uint8List get deviceKey => _slice(4);

  static bool matches(String expected, Object? actual) {
    if (actual is! String || actual.length != expected.length) return false;
    var diff = 0;
    for (var i = 0; i < expected.length; i++) {
      diff |= expected.codeUnitAt(i) ^ actual.codeUnitAt(i);
    }
    return diff == 0;
  }
}

/// Kênh đã xác thực: mỗi khung được mã hóa với một số đếm tăng dần, nên không
/// thể đọc trộm, sửa, đảo thứ tự hay phát lại lệnh cũ.
class RemoteSecureChannel {
  RemoteSecureChannel(
    this._frames, {
    required Uint8List sendKey,
    required Uint8List receiveKey,
  }) : _sendKey = SecretKey(Uint8List.fromList(sendKey)),
       _receiveKey = SecretKey(Uint8List.fromList(receiveKey)) {
    _frames.maxFrame = kRemoteSessionFrame;
    _ping = Timer.periodic(kRemotePingEvery, (_) => send({'t': 'ping'}));
  }

  static final DartChacha20 _cipher = DartChacha20.poly1305Aead();

  final RemoteFrameSocket _frames;
  final SecretKey _sendKey;
  final SecretKey _receiveKey;
  late final Timer _ping;
  int _sent = 0;
  int _received = 0;
  Future<void> _sending = Future.value();

  bool get isClosed => _frames.isClosed;

  static Uint8List _nonce(int counter) {
    final nonce = Uint8List(12);
    ByteData.sublistView(nonce).setUint64(4, counter);
    return nonce;
  }

  /// Khung được mã hóa và gửi đúng theo thứ tự gọi.
  Future<void> send(Map<String, Object?> message) {
    final nonce = _nonce(_sent++);
    return _sending = _sending.then((_) async {
      if (_frames.isClosed) return;
      final box = await _cipher.encrypt(
        utf8.encode(jsonEncode(message)),
        secretKey: _sendKey,
        nonce: nonce,
      );
      _frames.write([...box.cipherText, ...box.mac.bytes]);
    });
  }

  /// Gói tin tiếp theo, bỏ qua tín hiệu giữ kết nối.
  Future<Map<String, Object?>> receive() async {
    while (true) {
      final frame = await _frames.read(kRemoteSilenceLimit);
      if (frame.length < 16) throw const RemoteException('protocol');
      final split = frame.length - 16;
      final Map<String, Object?> message;
      try {
        final clear = await _cipher.decrypt(
          SecretBox(
            Uint8List.sublistView(frame, 0, split),
            nonce: _nonce(_received++),
            mac: Mac(Uint8List.sublistView(frame, split)),
          ),
          secretKey: _receiveKey,
        );
        message = jsonDecode(utf8.decode(clear)) as Map<String, Object?>;
      } catch (_) {
        throw const RemoteException('protocol');
      }
      if (message['t'] != 'ping') return message;
    }
  }

  Future<void> sendAndClose(Map<String, Object?> message) async {
    _ping.cancel();
    await send(message);
    await _frames.flushAndClose();
  }

  void close() {
    _ping.cancel();
    _frames.close();
  }
}

/// Địa chỉ trong mạng nội bộ, gồm cả máy này.
bool isPrivateRemoteAddress(InternetAddress address) {
  if (address.isLoopback) return true;
  if (address.type != InternetAddressType.IPv4) return false;
  final b = address.rawAddress;
  return b[0] == 10 ||
      (b[0] == 172 && b[1] >= 16 && b[1] < 32) ||
      (b[0] == 192 && b[1] == 168) ||
      (b[0] == 169 && b[1] == 254);
}

/// Địa chỉ IPv4 nội bộ của máy, card thật đứng trước card ảo.
Future<List<InternetAddress>> localRemoteAddresses() async {
  final virtual = RegExp(
    'vethernet|virtual|vmware|vbox|wsl|docker|tailscale|zerotier|vpn|utun',
    caseSensitive: false,
  );
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
  );
  final real = <InternetAddress>[];
  final other = <InternetAddress>[];
  for (final i in interfaces) {
    final usable = i.addresses.where(
      (a) => isPrivateRemoteAddress(a) && !a.isLoopback && !a.isLinkLocal,
    );
    (virtual.hasMatch(i.name) ? other : real).addAll(usable);
  }
  return [...real, ...other];
}
