import 'package:filter_calculator/data/history_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  HistoryEntry entry(String id,
          {String name = '', Map<String, double>? values}) =>
      HistoryEntry(
        id: id,
        createdAt: DateTime(2026, 8, 16, 12),
        name: name,
        modeTitle: 'Цилиндр — прямой режим (по β)',
        modeIndex: 0,
        values: values ?? {'height': 600, 'dOut': 400, 'flow': 3000},
      );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('пустое хранилище → пустой список', () async {
    expect(await HistoryStore().load(), isEmpty);
  });

  test('add + load: запись сохраняется с именем и значениями', () async {
    final store = HistoryStore();
    await store.add(entry('1', name: 'Объект «Цех №3»'));
    final items = await store.load();
    expect(items, hasLength(1));
    expect(items[0].name, 'Объект «Цех №3»');
    expect(items[0].displayTitle, 'Объект «Цех №3»');
    expect(items[0].values['dOut'], 400);
  });

  test('новые записи — в начале списка', () async {
    final store = HistoryStore();
    await store.add(entry('1'));
    await store.add(entry('2'));
    final items = await store.load();
    expect(items.map((e) => e.id), ['2', '1']);
  });

  test('remove удаляет запись', () async {
    final store = HistoryStore();
    await store.add(entry('1'));
    await store.add(entry('2'));
    await store.remove('1');
    final items = await store.load();
    expect(items.map((e) => e.id), ['2']);
  });

  test('clear очищает историю', () async {
    final store = HistoryStore();
    await store.add(entry('1'));
    await store.clear();
    expect(await store.load(), isEmpty);
  });

  test('легаси-JSON без поля name читается (совместимость)', () async {
    SharedPreferences.setMockInitialValues({
      'calc_history_v1':
          '[{"id":"9","createdAt":"2026-08-16T12:00:00.000","modeTitle":"Цилиндр S","modeIndex":1,"values":{"height":660}}]',
    });
    final items = await HistoryStore().load();
    expect(items, hasLength(1));
    expect(items[0].name, '');
    expect(items[0].displayTitle, 'Цилиндр S'); // fallback на режим
  });

  test('битый JSON не роняет загрузку', () async {
    SharedPreferences.setMockInitialValues({'calc_history_v1': '{broken'});
    expect(await HistoryStore().load(), isEmpty);
  });

  test('summary собирает ключевые размеры', () {
    final e = entry('1', values: {
      'height': 600,
      'dOut': 400,
      'flow': 3000,
    });
    expect(e.summary, contains('L 600 мм'));
    expect(e.summary, contains('⌀ 400 мм'));
    expect(e.summary, contains('Q 3000 м³/ч'));
  });
}
