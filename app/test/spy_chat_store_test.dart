import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/src/rust/spyjam.dart';
import 'package:spytify_ferrum/state/spy_chat_store.dart';

SpyJamMessageDto _message(String id, [String body = 'hi']) => SpyJamMessageDto(
  id: id,
  channelId: 'c',
  senderName: 'Cáo Đêm',
  body: body,
  reactions: const [],
  sharedAlbumCount: 0,
  createdAt: '',
);

void main() {
  late List<Completer<List<SpyJamMessageDto>>> fetches;
  late SpyChatStore store;
  List<String> shown() => [for (final m in store['k']) '${m.id}:${m.body}'];

  setUp(() {
    fetches = [];
    store = SpyChatStore(
      fetch: (_) {
        fetches.add(Completer());
        return fetches.last.future;
      },
      onChanged: (_) {},
    );
  });

  test('a load that overlaps a send does not hide the sent message', () async {
    store['k'] = [_message('1')];
    unawaited(store.refresh('k'));
    final sent = Completer<void>();
    store.add('k', _message('opt'));
    final write = store.write('k', () async {
      await sent.future;
      store.replace('k', 'opt', _message('2'));
    });

    // Lượt tải bắt đầu trước khi gửi chưa có tin mới.
    fetches[0].complete([_message('1')]);
    await pumpEventQueue();
    expect(shown(), ['1:hi', 'opt:hi']);

    // Đang gửi thì không tải.
    await store.refresh('k');
    expect(fetches, hasLength(1));

    sent.complete();
    await write;
    expect(shown(), ['1:hi', '2:hi']);
    fetches[1].complete([_message('1'), _message('2'), _message('3')]);
    await pumpEventQueue();
    expect(shown(), ['1:hi', '2:hi', '3:hi']);
  });

  test(
    'a load that overlaps an edit does not bring the old text back',
    () async {
      store['k'] = [_message('1', 'cũ')];
      unawaited(store.refresh('k'));
      store.replace('k', '1', _message('1', 'mới'));
      await store.write('k', () async {});
      fetches[0].complete([_message('1', 'cũ')]);
      await pumpEventQueue();
      expect(shown(), ['1:mới']);
    },
  );

  test('bot replies and unsent messages stay in place after a load', () async {
    store['k'] = [_message('1')];
    store.add('k', _message('opt', '/np'));
    store.addLocal('k', _message('bot', 'Đang phát'));
    store.replace('k', 'opt', _message('2', '/np'));
    store.add('k', _message('lost'));
    store.keepLocal('k', 'lost');

    final load = store.refresh('k');
    fetches[0].complete([_message('1'), _message('2', '/np'), _message('3')]);
    await load;
    expect(shown(), ['1:hi', '2:/np', 'bot:Đang phát', 'lost:hi', '3:hi']);

    store.removeMessage('k', 'bot');
    final again = store.refresh('k');
    fetches[1].complete([_message('1'), _message('2', '/np'), _message('3')]);
    await again;
    expect(shown(), ['1:hi', '2:/np', 'lost:hi', '3:hi']);
  });

  test('a load from before signing out is dropped', () async {
    unawaited(store.refresh('k'));
    store.clear();
    fetches[0].complete([_message('1')]);
    await pumpEventQueue();
    expect(store.contains('k'), isFalse);
  });
}
