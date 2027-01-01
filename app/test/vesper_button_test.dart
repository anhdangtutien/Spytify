import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/src/rust/cloud_auth.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/src/rust/spyjam.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/state/vesper_outfit.dart';
import 'package:spytify_ferrum/state/vesper_spot.dart';
import 'package:spytify_ferrum/widgets/appearance_picker.dart';
import 'package:spytify_ferrum/widgets/vesper_button.dart';
import 'package:spytify_ferrum/widgets/vesper_chibi.dart';
import 'package:spytify_ferrum/widgets/vesper_figure.dart';

final _song = TrackItem(
  id: 'yt_1',
  title: 'Bài 1',
  artist: 'Ca sĩ',
  album: '',
  durationSecs: BigInt.from(200),
  pathOrUrl: '1',
  source: TrackSource.youTube,
);

void main() {
  late FerrumController c;

  setUp(() => c = FerrumController(rustReady: false)..locale = 'vi');
  tearDown(() => c.dispose());

  Future<void> show(WidgetTester tester, Widget button, {bool still = false}) =>
      tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: still),
            child: Center(
              child: SizedBox(width: 300, child: Center(child: button)),
            ),
          ),
        ),
      );

  VesperChibiState chibi(WidgetTester tester) =>
      tester.state(find.byType(VesperChibi));

  double invite(WidgetTester tester) =>
      tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity;

  Future<void> wait(WidgetTester tester, [int ms = 400]) async {
    for (var i = 0; i < ms; i += 40) {
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  testWidgets('standing: invites until opened once, then on hover', (
    tester,
  ) async {
    await show(tester, VesperButton.stand(controller: c));
    expect(invite(tester), 1);
    expect(chibi(tester).shown, VesperMood.idle);

    c.vesper.markOpened();
    await wait(tester);
    expect(invite(tester), 0);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.byType(VesperButton)));
    await wait(tester);
    expect(invite(tester), 1);
    expect(chibi(tester).shown, VesperMood.greeting);

    await mouse.moveTo(Offset.zero);
    await wait(tester);
    expect(invite(tester), 0);
    expect(chibi(tester).shown, VesperMood.idle);
  });

  testWidgets('a tap opens the chat, jumps, and is remembered', (tester) async {
    await show(tester, VesperButton.stand(controller: c));
    await tester.tap(find.byType(VesperButton));
    await wait(tester);
    expect(c.vesper.opened, isTrue);
    expect(chibi(tester).shown, VesperMood.found);
    expect(find.byType(Dialog, skipOffstage: false), findsWidgets);
    await wait(tester, 1600);
    expect(chibi(tester).shown, VesperMood.idle);
  });

  testWidgets('the empty sides of the figure let taps through', (tester) async {
    await show(tester, VesperButton.stand(controller: c));
    final box = tester.getRect(find.byType(VesperButton));
    await tester.tapAt(box.centerLeft + const Offset(8, 0));
    await tester.pump();
    expect(c.vesper.opened, isFalse);
  });

  testWidgets('follows what is going on', (tester) async {
    await show(tester, VesperButton.card(controller: c));
    expect(find.text('Hôm nay nghe gì?'), findsOneWidget);

    await c.playTrack(_song, queue: [_song]);
    await wait(tester);
    expect(chibi(tester).shown, VesperMood.music);
    expect(chibi(tester).eyesShut, isTrue);
    expect(find.text('Đang nghe cùng bạn'), findsOneWidget);

    c.vesper
      ..tokensLeft = 0
      ..tokensResetAt = DateTime.now().add(const Duration(hours: 1))
      ..markOpened();
    await wait(tester);
    expect(chibi(tester).shown, VesperMood.sleep);

    // Qua giờ làm mới thì thức dậy.
    c.vesper.tokensResetAt = DateTime.now().subtract(const Duration(hours: 1));
    c.vesper
      ..opened = false
      ..markOpened();
    await wait(tester);
    expect(chibi(tester).shown, VesperMood.music);
  });

  testWidgets('sulks when the pointer stays without a click', (tester) async {
    await show(tester, VesperButton.stand(controller: c));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.byType(VesperButton)));
    await wait(tester, 2000);
    expect(chibi(tester).shown, VesperMood.greeting);
    await wait(tester, 4000);
    expect(chibi(tester).shown, VesperMood.annoyed);
    await mouse.moveTo(Offset.zero);
    await wait(tester);
    expect(chibi(tester).shown, VesperMood.idle);
  });

  testWidgets('wears what was picked, and changes back when premium ends', (
    tester,
  ) async {
    void plan({required bool premium}) => c.applyEntitlements('a', {
      'isPremium': premium,
      'premiumExpiresAt': null,
    });
    VesperOutfit worn() =>
        tester.widget<VesperChibi>(find.byType(VesperChibi)).outfit;

    c.authSession = const AuthSessionDto(
      userId: 'a',
      email: '',
      displayName: 'a',
      authenticated: true,
    );
    plan(premium: true);
    await show(tester, VesperButton.stand(controller: c));
    expect(worn(), VesperOutfit.spy);
    c.vesperOutfit = VesperOutfit.casual;
    await wait(tester);
    expect(worn(), VesperOutfit.casual);
    plan(premium: false);
    await wait(tester);
    expect(worn(), VesperOutfit.spy);
  });

  test('every pose has its pictures', () {
    for (final outfit in VesperOutfit.values) {
      for (final mood in VesperMood.values) {
        for (final name in mood.pictures(outfit)) {
          expect(File(name).existsSync(), isTrue, reason: name);
        }
      }
    }
  });

  testWidgets('blinks now and then, but not with reduced motion', (
    tester,
  ) async {
    Future<int> blinks() async {
      var seen = 0;
      for (var i = 0; i < 250; i++) {
        final before = chibi(tester).eyesShut;
        await tester.pump(const Duration(milliseconds: 40));
        if (!before && chibi(tester).eyesShut) seen++;
      }
      return seen;
    }

    await show(tester, VesperButton.round(controller: c));
    expect(await blinks(), inInclusiveRange(1, 5));
    await show(tester, VesperButton.round(controller: c), still: true);
    expect(await blinks(), 0);
  });

  testWidgets('every shape keeps its name for screen readers', (tester) async {
    final handle = tester.ensureSemantics();
    for (final button in [
      VesperButton.stand(controller: c),
      VesperButton.stand(controller: c, compact: true),
      VesperButton.card(controller: c),
      VesperButton.round(controller: c),
    ]) {
      await show(tester, button);
      expect(find.bySemanticsLabel('Hỏi Vesper'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    handle.dispose();
  });

  for (final (name, size) in [
    ('desktop', const Size(1440, 900)),
    ('small window', const Size(1024, 700)),
    ('phone', const Size(360, 740)),
  ]) {
    testWidgets('$name: the corner or the card, as chosen in Theme', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(SpytifyFerrumApp(controller: c));
      await tester.pumpAndSettle();
      await c.playTrack(_song, queue: [_song]);
      await tester.pumpAndSettle();
      // Mặc định đứng ở góc, và không đè lên thanh phát nhạc.
      final figure = find.byType(VesperButton);
      expect(figure, findsOneWidget);
      expect(tester.getSize(figure).width, lessThan(140));
      expect(figure.hitTestable(at: const Alignment(0, 0.8)), findsOneWidget);

      c.vesperSpot = VesperSpot.card;
      await tester.pumpAndSettle();
      expect(find.text('Đang nghe cùng bạn'), findsOneWidget);
      expect(tester.getSize(find.byType(VesperButton)).width, greaterThan(250));
      expect(tester.takeException(), isNull);
    });
  }

  for (final (name, size) in [
    ('desktop', const Size(1440, 900)),
    ('phone', const Size(360, 740)),
  ]) {
    testWidgets('$name: on every page, and the chat opens right there', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(SpytifyFerrumApp(controller: c));
      await tester.pumpAndSettle();
      await c.playTrack(_song, queue: [_song]);
      for (final spot in VesperSpot.values) {
        c.vesperSpot = spot;
        for (final section in NavSection.values) {
          if (section == NavSection.spyjam) c.setSpyJamShowFriends(true);
          c.setSection(section);
          await tester.pumpAndSettle();
          final vesper = find.byType(VesperButton);
          final page = c.section;
          expect(vesper, findsOneWidget, reason: '$spot $section');
          if (spot == VesperSpot.stand) {
            await tester.tapAt(
              tester.getRect(vesper).bottomCenter - const Offset(0, 40),
            );
          } else {
            // Thẻ ở Sóng có thể đang nằm dưới thanh phát nhạc.
            await Scrollable.maybeOf(tester.element(vesper))?.position
                .ensureVisible(tester.renderObject(vesper), alignment: 0.3);
            await tester.pump();
            await tester.tap(vesper);
          }
          await wait(tester, 1200);
          expect(find.byType(Dialog), findsOneWidget, reason: '$section');
          expect(c.section, page);
          Navigator.of(tester.element(find.byType(Dialog))).pop();
          await wait(tester, 600);
          expect(tester.takeException(), isNull);
        }
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('steps aside for the Spy Jam chat and voice room', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SpytifyFerrumApp(controller: c));
    c
      ..spyServers = const [
        SpyJamServerDto(id: 's1', name: 'Hội Cú Đêm', iconText: 'HC'),
      ]
      ..setSpyJamShowFriends(false)
      ..setSection(NavSection.spyjam);
    await tester.pumpAndSettle();
    final vesper = find.byType(VesperButton);
    // Có cột thành viên thì đứng trên cột đó, không chạm ô nhắn tin.
    expect(vesper, findsOneWidget);
    expect(
      tester
          .getRect(vesper)
          .overlaps(tester.getRect(find.byType(TextField).last)),
      isFalse,
    );
    tester.view.physicalSize = const Size(1100, 800);
    await tester.pumpAndSettle();
    expect(vesper, findsNothing);
    c.setSection(NavSection.library);
    await tester.pumpAndSettle();
    expect(vesper, findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the anime look keeps every shape working', (tester) async {
    c.vesperStyle = VesperStyle.anime;
    for (final button in [
      VesperButton.stand(controller: c),
      VesperButton.card(controller: c),
      VesperButton.round(controller: c),
    ]) {
      await show(tester, button);
      await wait(tester);
      expect(find.byType(VesperFigure), findsOneWidget);
      expect(find.byType(VesperChibi), findsNothing);
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.byType(VesperButton));
    await wait(tester);
    expect(c.vesper.opened, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  for (final style in VesperStyle.values) {
    testWidgets('the chat follows the look: ${style.name}', (tester) async {
      c.vesperStyle = style;
      await show(tester, VesperButton.card(controller: c));
      await tester.tap(find.byType(VesperButton));
      await wait(tester, 1200);
      final chat = find.byWidgetPredicate(
        (w) => w is VesperFigure && w.crop == null,
      );
      expect(
        find.descendant(of: chat, matching: find.byType(VesperChibi)),
        style == VesperStyle.chibi ? findsOneWidget : findsNothing,
      );
      if (style == VesperStyle.chibi) {
        await wait(tester, 4000);
        final chibi = find.descendant(
          of: chat,
          matching: find.byType(VesperChibi),
        );
        VesperMood mood() => tester.widget<VesperChibi>(chibi).mood;
        expect(mood(), VesperMood.idle);
        // Chọc liên tục thì dỗi, như bản anime.
        final box = tester.getRect(chibi);
        for (var i = 0; i < 5; i++) {
          await tester.tapAt(box.center);
          await wait(tester, 80);
        }
        await wait(tester);
        expect(mood(), VesperMood.annoyed);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('the choice is in the Theme settings', (tester) async {
    tester.view.physicalSize = const Size(480, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: ListenableBuilder(
            listenable: c,
            builder: (_, _) => SingleChildScrollView(
              child: SpyAppearancePicker(controller: c),
            ),
          ),
        ),
      ),
    );
    expect(c.vesperStyle, VesperStyle.mixed);
    for (final (label, style) in [
      ('Anime', VesperStyle.anime),
      ('Chibi', VesperStyle.chibi),
      ('Kết hợp', VesperStyle.mixed),
    ]) {
      await tester.tap(find.text(label));
      await tester.pump();
      expect(c.vesperStyle, style);
    }
    await tester.tap(find.text('Thẻ gọn'));
    await tester.pump();
    expect(c.vesperSpot, VesperSpot.card);
    await tester.tap(find.text('Đứng ở góc'));
    await tester.pump();
    expect(c.vesperSpot, VesperSpot.stand);
  });
}
