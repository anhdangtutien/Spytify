import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spytify_ferrum/main.dart';
import 'package:spytify_ferrum/platform/win32_bridge.dart';
import 'package:spytify_ferrum/src/rust/models.dart';
import 'package:spytify_ferrum/state/ferrum_controller.dart';
import 'package:spytify_ferrum/widgets/player_bar.dart';
import 'package:spytify_ferrum/widgets/top_bar.dart';
import 'package:spytify_ferrum/widgets/window_controls.dart';

void main() {
  testWidgets(
    'Ô tìm kiếm luôn hiện, Ctrl K đưa con trỏ vào mà không đổi trang',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final controller = FerrumController(rustReady: false)..locale = 'vi';
      await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
      await tester.pumpAndSettle();

      final search = find.byKey(const ValueKey('topbar-search'));
      final before = tester.getRect(search);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(
        find.descendant(of: search, matching: find.byType(TextField)),
      );
      expect(field.focusNode!.hasFocus, isTrue);
      expect(controller.section, NavSection.home);
      expect(tester.getRect(search), before);
    },
  );

  testWidgets(
    'Enter tìm đúng chữ đã gõ dù gợi ý hiện ngay dưới con trỏ chuột',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final controller = FerrumController(rustReady: false)
        ..locale = 'vi'
        ..history = [
          for (final title in ['Mấy Khi (Live)', 'Mấy Khi Remix'])
            TrackItem(
              id: title,
              title: title,
              artist: 'Ngọt',
              album: '',
              durationSecs: BigInt.from(180),
              pathOrUrl: title,
              source: TrackSource.youTube,
            ),
        ];
      await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
      await tester.pumpAndSettle();

      final search = find.byKey(const ValueKey('topbar-search'));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(
        location: tester.getRect(search).bottomLeft + const Offset(80, 60),
      );
      await tester.pump();

      final field = find.descendant(
        of: search,
        matching: find.byType(TextField),
      );
      await tester.showKeyboard(field);
      await tester.enterText(field, 'mấy khi');
      await tester.pumpAndSettle();
      expect(find.text('Mấy Khi (Live)'), findsWidgets);

      if (!await tester.sendKeyEvent(LogicalKeyboardKey.enter)) {
        await tester.testTextInput.receiveAction(TextInputAction.done);
      }
      await tester.pumpAndSettle();
      expect(controller.section, NavSection.search);
      expect(controller.searchQuery, 'mấy khi');
      expect(controller.searchResults, isNotEmpty);
    },
  );

  testWidgets('Nút thu nhỏ không còn ghi là ẩn xuống khay', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final controller = FerrumController(rustReady: false)..locale = 'vi';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SpyWindowControls(controller: controller)),
      ),
    );
    expect(find.byTooltip('Thu nhỏ'), findsOneWidget);
  });

  testWidgets('Khung app không tràn ở cửa sổ nhỏ nhất', (tester) async {
    tester.view.physicalSize = const Size(1040, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = FerrumController(rustReady: false)..locale = 'vi';
    await tester.pumpWidget(SpytifyFerrumApp(controller: controller));
    controller.setPlayerBarOpen(true);
    await tester.pumpAndSettle();
    controller.toggleSidebar();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.byType(SpyTopBar)).right, 1040);
    expect(find.byType(PlayerBar), findsOneWidget);
    expect(find.byTooltip('Thêm'), findsOneWidget);
  });

  testWidgets(
    'Thanh tiêu đề: nút nhận bấm ngay, nhấp đúp chỗ trống mới phóng to',
    (tester) async {
      final before = Win32Bridge.drawsWindowFrame;
      Win32Bridge.drawsWindowFrame = true;
      addTearDown(() => Win32Bridge.drawsWindowFrame = before);
      const channel = MethodChannel('spytify/platform');
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );

      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SpyWindowDragArea(
              child: Row(
                children: [
                  TextButton(onPressed: () => taps++, child: const Text('Nút')),
                  const Spacer(),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Nút'));
      expect(taps, 1, reason: 'không phải chờ cú nhấp thứ hai');
      await tester.pump(kDoubleTapMinTime);
      await tester.tap(find.text('Nút'));
      await tester.pump(kDoubleTapTimeout);
      expect(taps, 2);
      expect(calls, isEmpty);

      final empty = tester.getCenter(find.byType(Spacer));
      await tester.tapAt(empty);
      await tester.pump(kDoubleTapMinTime);
      await tester.tapAt(empty);
      await tester.pump(kDoubleTapTimeout);
      final maximize = calls.toList();
      expect(maximize, hasLength(1));

      await tester.drag(find.text('Nút'), const Offset(0, 60));
      await tester.pump(kDoubleTapTimeout);
      expect(calls, hasLength(2), reason: 'kéo từ nút vẫn dời cửa sổ');
      expect(calls.last, isNot(maximize.single));
    },
  );
}
