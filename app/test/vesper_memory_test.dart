import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/l10n/tr.dart';
import 'package:spytify_ferrum/services/local_store.dart';
import 'package:spytify_ferrum/src/rust/cloud_auth.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/vesper_chat.dart';
import 'package:spytify_ferrum/state/vesper_memory.dart';
import 'package:spytify_ferrum/widgets/vesper_panel.dart';

void main() {
  late LocalStore store;
  late String who;
  late List<Map<String, dynamic>> sent;
  late Map<String, dynamic>? answer;
  late List<String> asked;
  late VesperChat chat;

  setUp(() {
    spyLanguage = 'vi';
    store = LocalStore.memory();
    who = 'a';
    sent = [];
    asked = [];
    answer = {'ok': true, 'reply': 'Chào nha'};
    chat = VesperChat(
      post: (payload) async {
        sent.add(payload);
        return answer;
      },
      find: (_) async => null,
      recent: () => const [],
      store: store,
      account: () => who,
      pinStore: MemoryVesperPinStore(),
      onPinsChanged: () {},
      fromJson: (_) => null,
      taste: (said) async {
        asked.add(said);
        return {
          'artists': ['Vũ.'],
          'albums': <Object>[],
        };
      },
    );
  });
  tearDown(() {
    chat.dispose();
    spyLanguage = 'en';
  });

  test('a name told once is sent with every later chat', () async {
    answer = {
      'ok': true,
      'reply': 'Chào Triết',
      'learned': {
        'name': 'Triết',
        'likes': ['indie'],
        'dislikes': <String>[],
        'forget': <String>[],
      },
    };
    await chat.send('mình tên Triết, thích indie');
    expect((sent.last['known'] as Map)['name'], '');
    expect(chat.messages.last.learned!.name, 'Triết');

    // Mở app lại: cuộc trò chuyện mới, sổ cũ.
    final later = VesperMemory(store: store, account: () => who);
    addTearDown(later.dispose);
    expect(later.name, 'Triết');
    expect(later.likes, ['indie']);
    chat.clear();
    await chat.send('bạn biết tên tôi chưa');
    expect(sent.last['known'], {
      'name': 'Triết',
      'likes': ['indie'],
      'dislikes': <String>[],
    });
    // Biết rồi thì không báo đã ghi lần nữa.
    expect(chat.messages.last.learned, isNull);

    // Mỗi tài khoản một sổ.
    who = 'b';
    expect(chat.memory.isEmpty, isTrue);
    chat.memory.name = 'Nam';
    who = 'a';
    expect(chat.memory.name, 'Triết');
  });

  test('tastes move between lists, can be forgotten and stay short', () {
    final memory = chat.memory;
    memory.learn({
      'likes': ['Rap', 'rap', '  Đen  Vâu ', 5],
    });
    expect(memory.likes, ['Rap', 'Đen Vâu']);
    final learned = memory.learn({
      'dislikes': ['rap'],
    })!;
    expect(learned.dislikes, ['rap']);
    expect(memory.likes, ['Đen Vâu']);
    expect(memory.dislikes, ['rap']);
    final gone = memory.learn({
      'forget': ['RAP', 'chưa từng có'],
    })!;
    expect(gone.forgotten, ['RAP']);
    expect(memory.dislikes, isEmpty);
    memory
      ..add('Jazz', liked: true)
      ..add('Lofi', liked: false)
      ..rename('đen vâu', 'Lofi', liked: true);
    expect(memory.likes, ['Lofi', 'Jazz']);
    expect(memory.dislikes, isEmpty);
    memory.add('á' * 90, liked: true);
    expect(memory.likes.last.length, VesperMemory.maxChars);
    for (var i = 0; i < 30; i++) {
      memory.add('Ca sĩ $i', liked: true);
    }
    expect(memory.likes, hasLength(VesperMemory.maxItems));
    expect(memory.likes.last, 'Ca sĩ 29');
    memory.erase();
    expect(memory.isEmpty, isTrue);
  });

  test('a closed notebook is neither used nor written', () async {
    chat.memory
      ..name = 'Triết'
      ..remember = false;
    answer = {
      'ok': true,
      'reply': 'Dạ',
      'learned': {'name': 'Nam'},
    };
    await chat.send('mình tên Nam');
    expect(sent.last.containsKey('known'), isFalse);
    expect(sent.last.containsKey('remember'), isFalse);
    expect(chat.memory.name, 'Triết');
  });

  test('tastes are read only after the user agrees', () async {
    await chat.send('chào');
    chat.memory.taste = false;
    await chat.send('album Chill có gì');
    expect(asked, isEmpty);
    expect(sent.any((s) => s.containsKey('taste')), isFalse);
    chat.memory.taste = true;
    await chat.send('máy chủ chưa cho biết quyền');
    expect(asked, isEmpty);
    answer = {'ok': true, 'enabled': true, 'tasteAllowed': true};
    await chat.check();
    // Câu này về thì máy chủ báo đã hết Premium.
    answer = {'ok': true, 'reply': 'Dạ', 'tasteAllowed': false};
    await chat.send('album Chill có gì');
    asked.clear();
    await chat.send('bài đầu là gì');
    expect(asked, isEmpty);
    expect(sent.last.containsKey('taste'), isFalse);
    expect(sent.last.containsKey('known'), isTrue);
    chat.tasteAllowed = true;
    await chat.send('bài đầu là gì');
    expect(asked.single, 'bài đầu là gì\nbài đầu là gì');
    expect((sent.last['taste'] as Map)['artists'], ['Vũ.']);
  });

  test('a rated reply is shared only with permission', () async {
    for (var i = 0; i < 3; i++) {
      await chat.send('Tin $i');
    }
    sent.clear();
    final reply = chat.messages.last;
    await chat.rate(reply, true);
    expect((reply.liked, chat.askShareFor), (true, reply));
    expect(sent, isEmpty);
    await chat.answerShare(false);
    await chat.rate(reply, false);
    expect((reply.liked, chat.askShareFor), (false, null));
    expect(sent, isEmpty);

    chat.memory
      ..share = true
      ..name = 'Triết';
    await chat.rate(reply, true);
    final shared = sent.single;
    expect((shared['action'], shared['good']), ('feedback', true));
    expect(shared['name'], 'Triết');
    expect(shared['messages'], hasLength(4));
    expect(
      shared['id'],
      matches(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-'),
    );
    expect(chat.memory.shared, [shared['id']]);

    // Đổi ý thì sửa đúng đoạn cũ, bấm lại nút đang chọn thì xóa nó.
    await chat.rate(reply, false);
    expect((sent.last['id'], sent.last['good']), (shared['id'], false));
    await chat.rate(reply, false);
    expect(sent.last, {
      'action': 'forget_feedback',
      'ids': [shared['id']],
    });
    expect(reply.liked, isNull);
    expect(chat.memory.shared, isEmpty);
  });

  test('a failed share or delete is told and can be tried again', () async {
    await chat.send('Chào');
    chat.memory.share = true;
    answer = {'_httpError': true, 'status': 503};
    final reply = chat.messages.last;
    await chat.rate(reply, true);
    expect(reply.liked, isNull);
    expect(chat.error, isNotNull);
    // Có thể đã tới nơi trước khi mất mạng, nên vẫn giữ mã để xóa.
    expect(chat.memory.shared, hasLength(1));
    expect(await chat.forgetShared(), isFalse);
    expect(chat.memory.shared, hasLength(1));
    answer = {'ok': true};
    expect(await chat.forgetShared(), isTrue);
    expect(chat.memory.shared, isEmpty);
  });

  test('replies with emergency numbers are never rated', () async {
    answer = {'ok': true, 'reply': 'Bạn gọi 113 hoặc 115 ngay.'};
    await chat.send('cứu');
    chat.memory.share = true;
    sent.clear();
    await chat.rate(chat.messages.last, true);
    expect(chat.messages.last.liked, isNull);
    expect(sent, isEmpty);
  });

  for (final width in [320.0, 1440.0]) {
    testWidgets('the panel asks, notes and opens the notebook at $width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 844);
      addTearDown(tester.view.reset);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final c = FerrumController(rustReady: false)
        ..locale = 'vi'
        ..authSession = const AuthSessionDto(
          userId: 'a',
          email: '',
          displayName: 'a',
          authenticated: true,
        );
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showVesperPanel(context, c),
              child: const Text('open'),
            ),
          ),
        ),
      );
      Future<void> settle() async {
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
      }

      await tester.tap(find.text('open'));
      await settle();
      final v = c.vesper;
      v.messages.addAll([
        VesperMessage(mine: true, text: 'mình tên Triết, mê indie, ghét rap'),
        VesperMessage(
          mine: false,
          text: 'Chào Triết nha!',
          learned: (
            name: 'Triết',
            likes: ['indie'],
            dislikes: ['rap'],
            forgotten: [],
          ),
        ),
      ]);
      await v.check();
      v.trouble = null;
      v.memory.learn({
        'name': 'Triết',
        'likes': ['indie', 'Vũ.'],
        'dislikes': ['rap'],
      });
      // Free không bị hỏi, và trong sổ không bật lên được.
      v.tasteAllowed = false;
      await settle();
      expect(find.text('Cho xem', skipOffstage: false), findsNothing);
      await tester.tap(find.byTooltip('Sổ nhớ của Vesper'));
      await settle();
      expect(
        find.textContaining('Dành cho tài khoản Premium', skipOffstage: false),
        findsOneWidget,
      );
      Switch taste() => tester
          .widgetList<Switch>(find.byType(Switch, skipOffstage: false))
          .elementAt(1);
      expect(taste().onChanged, isNull);
      v.tasteAllowed = true;
      v.memory.remember = true;
      await settle();
      expect(taste().onChanged, isNotNull);
      await tester.ensureVisible(find.text('indie'));
      await tester.tap(find.text('indie'));
      await settle();
      await tester.enterText(
        find.widgetWithText(TextField, 'indie'),
        'Indie Việt',
      );
      await settle();
      await tester.ensureVisible(find.byTooltip('Lưu'));
      await tester.tap(find.byTooltip('Lưu'));
      await settle();
      expect(v.memory.likes, ['Indie Việt', 'Vũ.']);
      await tester.ensureVisible(find.byTooltip('Bỏ rap'));
      await tester.tap(find.byTooltip('Bỏ rap'));
      await settle();
      expect(v.memory.dislikes, isEmpty);
      v.memory
        ..rename('Indie Việt', 'indie', liked: true)
        ..add('rap', liked: false);
      await tester.tap(find.byTooltip('Đóng').last);
      await settle();
      final list = find.byType(Scrollable).first;
      Future<void> reach(Finder target) =>
          tester.scrollUntilVisible(target, 60, scrollable: list);

      expect(
        find.textContaining('Đã ghi vào sổ', skipOffstage: false),
        findsOneWidget,
      );
      await reach(find.text('Cho xem'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Cho xem'));
      await settle();
      expect(v.memory.taste, isTrue);
      expect(find.text('Cho xem', skipOffstage: false), findsNothing);

      await tester.ensureVisible(find.byTooltip('Câu này hay'));
      await settle();
      expect(
        tester.getSize(find.byTooltip('Câu này hay')).height,
        greaterThanOrEqualTo(44),
      );
      await tester.tap(find.byTooltip('Câu này hay'));
      await settle();
      await reach(find.text('Không'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Không'));
      await settle();
      expect(v.memory.share, isFalse);

      await tester.tap(find.byTooltip('Sổ nhớ của Vesper'));
      await settle();
      expect(find.byTooltip('Bỏ indie'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(1), 'Minh Triết');
      expect(v.memory.name, 'Minh Triết');
      await tester.ensureVisible(find.byTooltip('Bỏ indie'));
      await tester.tap(find.byTooltip('Bỏ indie'));
      await settle();
      expect(v.memory.likes, ['Vũ.']);
      await tester.ensureVisible(find.text('Chia sẻ khi bấm 👍 👎'));
      await settle();
      await tester.tap(find.text('Xóa sổ nhớ'));
      await settle();
      await tester.tap(find.text('Xóa'));
      await settle();
      expect(v.memory.isEmpty, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
