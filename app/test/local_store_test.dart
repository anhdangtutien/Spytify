import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/services/local_store.dart';

void main() {
  test('Reads the newest value while older writes are still running', () async {
    final written = <String>[];
    final firstWrite = Completer<void>();
    final store = LocalStore(
      load: (_) => '1',
      save: (_, json) async {
        if (written.isEmpty) await firstWrite.future;
        written.add(json);
      },
    );
    expect(store.read('a'), 1);
    unawaited(store.write('a', 2));
    final last = store.write('a', 3);
    expect(store.read('a'), 3);
    firstWrite.complete();
    await last;
    expect(written, ['2', '3']);
  });

  test('Never overwrites data it could not read', () async {
    var locked = true;
    final written = <String>[];
    final store = LocalStore(
      load: (_) => locked ? throw Exception('locked') : '[1]',
      save: (_, json) async => written.add(json),
    );
    expect(store.read('history'), isNull);
    await store.write('history', []);
    expect(written, isEmpty);
    locked = false;
    expect(store.read('history'), [1]);
    await store.write('history', [2]);
    expect(written, ['[2]']);
  });
}
