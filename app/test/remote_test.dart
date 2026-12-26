import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/screens/remote_screen.dart';
import 'package:spytify_ferrum/services/remote/remote_client.dart';
import 'package:spytify_ferrum/services/remote/remote_host.dart';
import 'package:spytify_ferrum/services/remote/remote_models.dart';
import 'package:spytify_ferrum/services/remote/remote_wire.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/theme/spytify_theme.dart';
import 'package:spytify_ferrum/widgets/remote_modal.dart';

class _FakePlayer extends ChangeNotifier implements RemotePlayer {
  final List<String> log = [];

  @override
  List<Object> queue = [
    for (var i = 0; i < 5; i++)
      RemoteTrack(id: 't$i', title: 'Bài bí mật $i', artist: 'Ca sĩ $i'),
  ];

  @override
  RemotePlayback playback = const RemotePlayback(
    hasTrack: true,
    trackId: 't0',
    title: 'Bài bí mật 0',
    artist: 'Ca sĩ 0',
    duration: 200,
    volume: 0.5,
  );

  void _set(RemotePlayback next, String entry) {
    playback = next;
    log.add(entry);
    notifyListeners();
  }

  @override
  Listenable get changes => this;
  @override
  RemoteTrack describe(Object track) => track as RemoteTrack;
  @override
  Future<void> setPlaying(bool playing) async =>
      _set(playback.copyWith(playing: playing), playing ? 'play' : 'pause');
  @override
  Future<void> next() async =>
      _set(playback.copyWith(queueIndex: playback.queueIndex + 1), 'next');
  @override
  Future<void> previous() async => _set(playback, 'prev');
  @override
  Future<void> seek(int seconds) async =>
      _set(playback.copyWith(position: seconds.toDouble()), 'seek $seconds');
  @override
  Future<void> setVolume(double volume) async =>
      _set(playback.copyWith(volume: volume), 'volume $volume');
  @override
  Future<void> toggleShuffle() async =>
      _set(playback.copyWith(shuffle: !playback.shuffle), 'shuffle');
  @override
  Future<void> cycleRepeat() async =>
      _set(playback.copyWith(repeat: 'one'), 'repeat');
  @override
  Future<void> playQueueIndex(int index) async =>
      _set(playback.copyWith(queueIndex: index), 'jump $index');
  @override
  Future<void> removeFromQueue(int index) async {
    queue = [...queue]..removeAt(index);
    _set(playback, 'remove $index');
  }

  @override
  Future<void> moveInQueue(int from, int to) async {
    final updated = [...queue];
    final track = updated.removeAt(from);
    queue = updated..insert(to, track);
    _set(playback, 'move $from $to');
  }
}

/// Người đứng giữa đường truyền: ghi lại mọi thứ và có thể phát lại khung.
class _Tap {
  late final ServerSocket server;
  final captured = BytesBuilder();
  Uint8List? lastToHost;
  Socket? toHost;

  static Future<_Tap> start(int hostPort) async {
    final tap = _Tap();
    tap.server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    tap.server.listen((client) async {
      final host = tap.toHost = await Socket.connect('127.0.0.1', hostPort);
      client.listen(
        (d) {
          tap.captured.add(d);
          tap.lastToHost = d;
          host.add(d);
        },
        onDone: host.destroy,
        onError: (_) => host.destroy(),
      );
      host.listen(
        (d) {
          tap.captured.add(d);
          client.add(d);
        },
        onDone: client.destroy,
        onError: (_) => client.destroy(),
      );
      for (final s in [client, host]) {
        unawaited(s.done.then<void>((_) {}, onError: (_) {}));
      }
    });
    return tap;
  }
}

Future<void> _until(bool Function() done, [String? reason]) async {
  final clock = Stopwatch()..start();
  while (!done()) {
    if (clock.elapsed > const Duration(seconds: 12)) {
      fail('Chờ quá lâu: ${reason ?? ''}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

Matcher _remoteError(String code) =>
    throwsA(isA<RemoteException>().having((e) => e.code, 'code', code));

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await (FontLoader(kSpyTextFont)
          ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-Regular.ttf')))
        .load();
  });

  group('Remote qua mạng thật', () {
    late _FakePlayer player;
    late MemoryRemoteStore hostStore;
    late RemoteHost host;
    late MemoryRemoteStore phoneStore;
    late RemoteClient phone;
    late RemoteHostInfo target;

    RemoteHost newHost({Duration life = const Duration(minutes: 5)}) =>
        RemoteHost(
          player: player,
          store: hostStore,
          name: 'PC',
          port: 0,
          codeLifetime: life,
        );
    RemoteClient newPhone([RemoteStore? store]) =>
        RemoteClient(store: store ?? MemoryRemoteStore(), deviceName: 'iPhone');

    setUp(() async {
      player = _FakePlayer();
      hostStore = MemoryRemoteStore();
      phoneStore = MemoryRemoteStore();
      host = newHost();
      await host.start();
      phone = newPhone(phoneStore);
      target = (await phone.probe('127.0.0.1', port: host.boundPort))!;
    });

    tearDown(() {
      phone.dispose();
      host.dispose();
    });

    Future<void> pair() async {
      host.beginPairing();
      await phone.pair(target, formatRemoteCode(host.pairingCode!));
      await _until(() => phone.queue.isNotEmpty && phone.playback.hasTrack);
    }

    test('ghép đôi rồi điều khiển được mọi thứ', () async {
      await pair();
      expect(host.pairingCode, isNull, reason: 'mã chỉ dùng một lần');
      expect(host.devices.single.name, 'iPhone');
      expect(host.devices.single.connected, isTrue);
      expect(phone.playback.title, 'Bài bí mật 0');
      expect(phone.queue, hasLength(5));

      phone.togglePlay();
      phone.seek(42);
      phone.setVolume(0.8);
      phone.next();
      phone.previous();
      phone.toggleShuffle();
      phone.cycleRepeat();
      phone.jumpTo(3);
      await _until(() => player.log.length >= 8);
      expect(player.log, [
        'play',
        'seek 42',
        'volume 0.8',
        'next',
        'prev',
        'shuffle',
        'repeat',
        'jump 3',
      ]);
      await _until(() => phone.playback.queueIndex == 3);
      expect(phone.playback.repeat, 'one');
      expect(phone.playback.shuffle, isTrue);

      // Hai lệnh xóa liền nhau: lệnh sau tính theo hàng chờ đã đổi.
      phone.removeAt(1);
      phone.removeAt(1);
      phone.move(0, 2);
      await _until(() => player.log.length >= 11);
      expect(
        [for (final t in player.queue) (t as RemoteTrack).id],
        ['t3', 't4', 't0'],
      );
      await _until(() => phone.queueTotal == 3);
      expect([for (final t in phone.queue) t.id], ['t3', 't4', 't0']);
    });

    test('đổi trên máy tính hiện ngay trên điện thoại', () async {
      await pair();
      final clock = Stopwatch()..start();
      await player.setVolume(0.25);
      await _until(() => phone.playback.volume == 0.25);
      expect(clock.elapsedMilliseconds, lessThan(1000));
    });

    test('nối lại bằng khóa đã lưu, kể cả sau khi mở lại app', () async {
      await pair();
      final port = host.boundPort;
      phone.dispose();
      host.dispose();

      host = RemoteHost(
        player: player,
        store: hostStore,
        name: 'PC',
        port: port,
      );
      await host.restore();
      expect(host.running, isTrue);
      expect(host.pairingCode, isNull);
      phone = newPhone(phoneStore);
      await phone.load();
      await phone.connect(target.id);
      await _until(() => phone.playback.hasTrack);
      phone.next();
      await _until(() => player.log.contains('next'));
    });

    test('mã sai bị từ chối và khóa sau 5 lần', () async {
      host.beginPairing();
      final code = host.pairingCode!;
      final wrong = '${code.substring(0, 7)}${code[7] == 'A' ? 'B' : 'A'}';
      for (var i = 0; i < 5; i++) {
        await expectLater(phone.pair(target, wrong), _remoteError('bad_code'));
      }
      expect(host.pairingLocked, isTrue);
      expect(host.pairingCode, isNull);
      await expectLater(
        phone.pair(target, code),
        _remoteError('pairing_closed'),
      );
      expect(host.devices, isEmpty);
      expect(player.log, isEmpty);
    });

    test('mã hết hạn, và mã đã dùng không dùng lại được', () async {
      host.beginPairing();
      final code = host.pairingCode!;
      await phone.pair(target, code);
      final other = newPhone();
      addTearDown(other.dispose);
      await expectLater(
        other.pair(target, code),
        _remoteError('pairing_closed'),
      );

      final brief = newHost(life: const Duration(milliseconds: 50));
      addTearDown(brief.dispose);
      await brief.start();
      brief.beginPairing();
      final old = brief.pairingCode!;
      await _until(() => brief.pairingCode == null);
      final info = await other.probe('127.0.0.1', port: brief.boundPort);
      await expectLater(other.pair(info!, old), _remoteError('pairing_closed'));
    });

    test('thiết bị lạ hoặc sai khóa không vào được', () async {
      await pair();
      final saved = await phoneStore.load('spytify_remote_client');

      // Biết đúng mã thiết bị nhưng không có khóa.
      final forged = MemoryRemoteStore();
      final hosts = [
        {
          ...(saved['hosts']! as List).single as Map<String, Object?>,
          'key': base64.encode(Uint8List(32)),
        },
      ];
      await forged.save('spytify_remote_client', {...saved, 'hosts': hosts});
      final impostor = newPhone(forged);
      addTearDown(impostor.dispose);
      await impostor.load();
      await impostor.connect(target.id);
      await _until(() => impostor.link == RemoteLink.unpaired);

      final stranger = MemoryRemoteStore();
      await stranger.save('spytify_remote_client', {
        ...saved,
        'id': 'nguoi-la',
      });
      final unknown = newPhone(stranger);
      addTearDown(unknown.dispose);
      await unknown.load();
      await unknown.connect(target.id);
      await _until(() => unknown.link == RemoteLink.unpaired);

      expect(impostor.queue, isEmpty);
      expect(unknown.queue, isEmpty);
      expect(phone.link, RemoteLink.connected);
      expect(player.log, isEmpty);
    });

    test('gửi lệnh thẳng, HTTP hoặc khung quá lớn đều bị đóng', () async {
      List<int> frame(String text) {
        final body = utf8.encode(text);
        final length = ByteData(4)..setUint32(0, body.length);
        return [...length.buffer.asUint8List(), ...body];
      }

      for (final attack in [
        frame('{"t":"cmd","a":"next"}'),
        frame('{"t":"cmd","a":"next","v":1,"id":"x"}'),
        frame('{"t":"pair","v":1,"id":"x","pk":"AAAA"}'),
        frame('khong phai json'),
        utf8.encode('POST /api/next?code=SPY-7492 HTTP/1.1\r\n\r\n'),
        [0x7f, 0xff, 0xff, 0xff, 1, 2, 3],
      ]) {
        final socket = await Socket.connect('127.0.0.1', host.boundPort);
        unawaited(socket.done.then<void>((_) {}, onError: (_) {}));
        socket.add(attack);
        final reply = <int>[];
        try {
          await socket
              .listen(reply.addAll)
              .asFuture<void>()
              .timeout(const Duration(seconds: 3));
        } on SocketException catch (_) {}
        socket.destroy();
        expect(
          utf8.decode(reply, allowMalformed: true),
          isNot(contains('Bài bí mật')),
        );
      }
      expect(player.log, isEmpty);
    });

    test('nghe lén không thấy gì, phát lại lệnh cũ bị chặn', () async {
      final tap = await _Tap.start(host.boundPort);
      addTearDown(tap.server.close);
      host.beginPairing();
      final code = host.pairingCode!;
      await phone.pair(
        RemoteHostInfo(
          id: target.id,
          name: target.name,
          address: '127.0.0.1',
          port: tap.server.port,
        ),
        code,
      );
      await _until(() => phone.queue.isNotEmpty);
      phone.next();
      await _until(() => player.log.length == 1);

      final seen = utf8.decode(tap.captured.toBytes(), allowMalformed: true);
      expect(seen, contains('"t":"pair"'), reason: 'đúng là có nghe được');
      expect(seen, isNot(contains('bí mật')));
      expect(seen, isNot(contains(code)));
      expect(seen, isNot(contains(base64.encode(host.devices.single.key))));

      tap.toHost!.add(tap.lastToHost!);
      await _until(() => host.connectedCount == 0);
      expect(player.log, ['next']);
    });

    test('gỡ điện thoại thì ngắt ngay và phải ghép lại', () async {
      await pair();
      await host.forget(host.devices.single.id);
      await _until(() => phone.link == RemoteLink.unpaired);
      phone.next();
      await phone.connect(target.id);
      await _until(() => phone.link == RemoteLink.unpaired);
      expect(player.log, isEmpty);
      expect(host.connectedCount, 0);
    });

    test('lệnh theo hàng chờ cũ bị bỏ và hàng chờ được gửi lại', () async {
      await pair();
      // Đổi hàng chờ mà điện thoại chưa kịp biết.
      player.queue = player.queue.reversed.toList();
      phone.removeAt(1);
      await _until(() => phone.queue.length == 5);
      expect(player.log, isEmpty);
      expect(phone.queue.first.id, 't4');
    });
  });

  testWidgets('tường lửa chặn thì có nút cho phép, cho phép xong thì ẩn', (
    tester,
  ) async {
    const channel = MethodChannel('spytify/platform');
    final messenger = tester.binding.defaultBinaryMessenger;
    var answer = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      return switch (call.method) {
        'remoteFirewallAllowed' => false,
        'remoteFirewallAllow' => answer,
        _ => null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final controller = FerrumController()..locale = 'vi';
    addTearDown(controller.dispose);
    await tester.runAsync(controller.remoteHost.start);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showRemoteModal(context, controller),
            child: const Text('mở'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('mở'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Tường lửa Windows đang chặn'), findsOneWidget);

    await tester.tap(find.text('Cho phép kết nối'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Windows chưa cho phép'), findsOneWidget);

    answer = true;
    await tester.tap(find.text('Cho phép kết nối'));
    await tester.pumpAndSettle();
    expect(find.text('Cho phép kết nối'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.runAsync(controller.remoteHost.stop);
  }, skip: !Platform.isWindows);

  test('chỉ nhận địa chỉ mạng nội bộ', () {
    expect(RemoteClient.parseAddress('192.168.1.5')?.port, kRemotePort);
    expect(RemoteClient.parseAddress('10.0.0.2:99')?.port, 99);
    expect(RemoteClient.parseAddress('8.8.8.8'), isNull);
    expect(RemoteClient.parseAddress('spytify.stream'), isNull);
    expect(normalizeRemoteCode(' abcd-2345 '), 'ABCD2345');
  });

  for (final size in const [Size(390, 844), Size(320, 568)]) {
    testWidgets('màn hình điều khiển vừa khung ${size.width.toInt()}', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controller = FerrumController();
      addTearDown(controller.dispose);
      final client = RemoteClient(
        store: MemoryRemoteStore(),
        deviceName: 'iPhone',
      );
      addTearDown(client.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: RemoteScreen(controller: controller, client: client),
        ),
      );
      expect(tester.takeException(), isNull);

      client
        ..current = const RemoteHostInfo(
          id: 'a',
          name: 'Máy tính phòng khách',
          address: '192.168.1.5',
        )
        ..link = RemoteLink.connected
        ..playback = const RemotePlayback(
          hasTrack: true,
          trackId: 't0',
          title: 'Một tên bài hát rất dài để thử xuống dòng trên màn hình nhỏ',
          artist: 'Nghệ sĩ',
          position: 61,
          duration: 200,
          volume: 0.5,
        )
        ..queue = const [
          RemoteTrack(id: 't0', title: 'Bài đầu', artist: 'A'),
          RemoteTrack(id: 't0', title: 'Bài đầu', artist: 'A'),
          RemoteTrack(id: 't1', title: 'Bài sau', artist: 'B'),
        ]
        ..queueTotal = 3;
      client.togglePlay();
      client.togglePlay();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(find.text('Máy tính phòng khách'), findsOneWidget);
      expect(find.text('3:20'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Bài sau'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
