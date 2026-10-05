// #210: нормализация «пример + скрыта» в рабочих файлах нового формата.
//
// Состояние появилось у тех, кто обновлялся 2.3.0 → 2.4/2.5: побайтная
// миграция #116 пометила примером заводскую запись, удалённую в 2.3.0
// (запись в items, имя в hidden). При загрузке файла нового формата
// (ключ examples есть) имя из examples ∩ hidden теперь обрабатывается
// как remove() примера (#185): из examples убирается; нетронутая запись
// уходит из items, надгробие остаётся; изменённая остаётся скрытой.
// То же — при «Импорт JSON (заменить)» вставленного рабочего файла
// (тесты (з)/(з2)).
//
// Рабочие файлы собираются из текущего ассета. «Канон 2.5» — запись без
// efficiencyMin (ассет v1, #160 B добавила только этот ключ), «канон 2.6»
// — запись как в ассете. Запись в файл считается обёрткой над настоящим
// атомарным писателем.
import 'dart:convert';
import 'dart:io';

import 'package:filter_calculator/data/atomic_write.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/dust.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/ui/materials_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const materialsAsset = 'assets/materials_factory.json';
  const dustAsset = 'assets/dust_factory.json';
  const hiddenName = 'М709';

  late Directory dir;
  var writes = 0;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('hidden_examples210_');
    writes = 0;
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  File materialsFile() => File('${dir.path}/materials.json');
  File dustFile() => File('${dir.path}/dust.json');

  Future<void> countingWriter(File f, String contents) {
    writes++;
    return writeTextFileAtomic(f, contents);
  }

  CatalogStore<FilterMaterial> materials() => CatalogStore<FilterMaterial>(
        factoryLoader: () async => File(materialsAsset).readAsStringSync(),
        workingFileLoader: () async => materialsFile(),
        fromJson: FilterMaterial.fromJson,
        toJson: (m) => m.toJson(),
        nameOf: (m) => m.name,
        writer: countingWriter,
      );

  CatalogStore<DustType> dust() => CatalogStore<DustType>(
        factoryLoader: () async => File(dustAsset).readAsStringSync(),
        workingFileLoader: () async => dustFile(),
        fromJson: DustType.fromJson,
        toJson: (d) => d.toJson(),
        nameOf: (d) => d.name,
        writer: countingWriter,
      );

  Map<String, dynamic> asset(String path) =>
      jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

  /// Рабочий файл нового формата (#116): все заводские записи — примеры,
  /// [hidden] — ещё и скрыто. [canon26] false — записи без efficiencyMin
  /// (файл 2.4/2.5, baseVersion 1), true — как в ассете (baseVersion =
  /// версии ассета). [edit] — правка записи [hidden] в файле.
  /// Документ рабочего файла (как exportJson) — см. [writeMaterials].
  Map<String, dynamic> materialsDoc(
      {bool canon26 = false,
      String? hidden = hiddenName,
      bool keepHiddenItem = true,
      void Function(Map<String, dynamic>)? edit}) {
    final a = asset(materialsAsset);
    final items = [
      for (final e in a['items'] as List<dynamic>)
        if (canon26)
          Map<String, dynamic>.of(e as Map<String, dynamic>)
        else
          Map<String, dynamic>.of(e as Map<String, dynamic>)
            ..remove('efficiencyMin'),
    ];
    final names = [
      for (final e in items) normalizeEntryName(e['name'] as String)
    ];
    if (hidden != null) {
      if (edit != null) edit(items.firstWhere((e) => e['name'] == hidden));
      if (!keepHiddenItem) items.removeWhere((e) => e['name'] == hidden);
    }
    return {
      'baseVersion': canon26 ? a['version'] : 1,
      'items': items,
      'hidden': [if (hidden != null) normalizeEntryName(hidden)],
      'examples': names,
      'examplesRemoved': false,
    };
  }

  void writeMaterials(
          {bool canon26 = false,
          String? hidden = hiddenName,
          bool keepHiddenItem = true,
          void Function(Map<String, dynamic>)? edit}) =>
      materialsFile().writeAsStringSync(jsonEncode(materialsDoc(
          canon26: canon26,
          hidden: hidden,
          keepHiddenItem: keepHiddenItem,
          edit: edit)));

  Map<String, dynamic> saved(File f) =>
      jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;

  List<String> names(Iterable<Object?> items, String Function(Object?) n) =>
      [for (final i in items) n(i)];

  /// Видимые примеры — то, что пользователь видит помеченным на экране.
  int visibleExamples<T>(CatalogStore<T> s, String Function(T) nameOf) =>
      s.items.where((m) => s.isExample(nameOf(m))).length;

  /// Общие проверки (а)/(а2): после загрузки скрытая М709 — как после
  /// remove() примера в текущей версии.
  void expectRemovedLikeExample(CatalogStore<FilterMaterial> s) {
    expect(s.isExample(hiddenName), isFalse);
    expect(s.isHidden(hiddenName), isTrue);
    expect(names(s.allItems, (m) => (m as FilterMaterial).name),
        isNot(contains(hiddenName)),
        reason: 'нетронутая скрытая запись осталась во внутреннем списке');
    expect(s.examplesCount, visibleExamples(s, (m) => m.name));
    expect(s.examplesCount, 17);
    final doc = saved(materialsFile());
    expect(doc['examples'], isNot(contains(normalizeEntryName(hiddenName))),
        reason: 'файл не пересохранён без М709 в examples');
    expect(doc['hidden'], contains(normalizeEntryName(hiddenName)));
    expect(doc['examplesRemoved'], isFalse);
  }

  test(
      '(а) М709 в examples, hidden и items, запись = канон 2.5 (без '
      'efficiencyMin) → не пример, нет в allItems, скрыта', () async {
    writeMaterials();
    final s = materials();
    await s.load();
    expectRemovedLikeExample(s);
  });

  test('(а2) то же, запись = канон 2.6 с efficiencyMin → тот же результат',
      () async {
    writeMaterials(canon26: true);
    final s = materials();
    await s.load();
    expectRemovedLikeExample(s);
    expect(writes, 1, reason: 'один раз — только нормализация');
  });

  test(
      '(б) запись изменена (perm) → в allItems с правкой, скрыта, не '
      'пример, efficiencyMin не получила', () async {
    writeMaterials(edit: (e) => e['perm'] = 216);
    final s = materials();
    await s.load();
    final m = s.find(hiddenName);
    expect(m, isNotNull, reason: 'изменённая скрытая запись пропала');
    expect(m!.perm, 216, reason: 'правка затёрта');
    expect(m.efficiencyMin, isNull);
    expect(s.isHidden(hiddenName), isTrue);
    expect(s.isExample(hiddenName), isFalse);
    expect(names(s.items, (m) => (m as FilterMaterial).name),
        isNot(contains(hiddenName)));
    expect(s.examplesCount, 17);
    final rec = (saved(materialsFile())['items'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .firstWhere((e) => e['name'] == hiddenName);
    expect(rec['perm'], 216);
  });

  test(
      '(в) имя в examples и hidden, записи в items нет → убрано из '
      'examples', () async {
    writeMaterials(keepHiddenItem: false, canon26: true);
    final s = materials();
    await s.load();
    expect(s.isExample(hiddenName), isFalse);
    expect(s.isHidden(hiddenName), isTrue);
    expect(s.find(hiddenName), isNull);
    expect(s.examplesCount, 17);
    expect(saved(materialsFile())['examples'],
        isNot(contains(normalizeEntryName(hiddenName))));
  });

  test(
      '(г) идемпотентность: повторная загрузка нормализованного файла '
      'ничего не пишет', () async {
    writeMaterials(canon26: true);
    await materials().load();
    expect(writes, 1);
    final content = materialsFile().readAsStringSync();

    writes = 0;
    final again = materials();
    await again.load();
    expect(writes, 0, reason: 'повторная загрузка переписала файл');
    expect(materialsFile().readAsStringSync(), content);
    expect(again.examplesCount, 17);
  });

  test('(д) чистый файл без пересечения → файл не переписан', () async {
    writeMaterials(canon26: true, hidden: null);
    final content = materialsFile().readAsStringSync();
    final s = materials();
    await s.load();
    expect(writes, 0);
    expect(materialsFile().readAsStringSync(), content);
    expect(s.examplesCount, 18);
  });

  test('(е) пыль: тот же сценарий (а)', () async {
    final a = asset(dustAsset);
    final items = [
      for (final e in a['items'] as List<dynamic>)
        Map<String, dynamic>.of(e as Map<String, dynamic>),
    ];
    final hidden = items.first['name'] as String;
    dustFile().writeAsStringSync(jsonEncode({
      'baseVersion': a['version'],
      'items': items,
      'hidden': [normalizeEntryName(hidden)],
      'examples': [
        for (final e in items) normalizeEntryName(e['name'] as String)
      ],
      'examplesRemoved': false,
    }));
    final s = dust();
    await s.load();
    expect(s.isExample(hidden), isFalse);
    expect(s.isHidden(hidden), isTrue);
    expect(names(s.allItems, (d) => (d as DustType).name),
        isNot(contains(hidden)));
    expect(s.examplesCount, items.length - 1);
    expect(s.examplesCount, visibleExamples(s, (d) => d.name));
    expect(saved(dustFile())['examples'],
        isNot(contains(normalizeEntryName(hidden))));
    expect(writes, 1);
  });

  // (з) «Импорт JSON (заменить)» полного рабочего файла 2.4/2.5
  // (exportJson: examples и hidden как есть) — нормализация сразу, без
  // перезагрузки.
  test(
      '(з) importJson файла 2.4/2.5, М709 в examples и hidden, запись = '
      'канон → сразу после импорта не пример, нет в allItems, скрыта',
      () async {
    final s = materials();
    await s.load(); // первый запуск: рабочий файл — копия ассета
    await s.importJson(jsonEncode(materialsDoc()));

    expect(s.isExample(hiddenName), isFalse);
    expect(s.isHidden(hiddenName), isTrue);
    expect(names(s.allItems, (m) => (m as FilterMaterial).name),
        isNot(contains(hiddenName)),
        reason: 'импорт оставил нетронутую скрытую запись в списке');
    expect(s.examplesCount, visibleExamples(s, (m) => m.name));
    expect(s.examplesCount, 17);
    expect(saved(materialsFile())['examples'],
        isNot(contains(normalizeEntryName(hiddenName))),
        reason: 'в записанном файле М709 осталась в examples');
  });

  test(
      '(з2) importJson того же файла с изменённой М709 → осталась в '
      'allItems с правкой, скрыта, не пример', () async {
    final s = materials();
    await s.load();
    await s.importJson(jsonEncode(materialsDoc(edit: (e) => e['perm'] = 216)));

    expect(s.find(hiddenName)?.perm, 216);
    expect(s.isHidden(hiddenName), isTrue);
    expect(s.isExample(hiddenName), isFalse);
    expect(s.examplesCount, 17);
  });

  testWidgets(
      '(ж) «Материалы» → «Удалить все примеры»: число в диалоге '
      'равно числу видимых примеров', (tester) async {
    writeMaterials(canon26: true);
    final s = materials();
    await tester.runAsync(s.load);
    final visible = visibleExamples(s, (m) => m.name);
    expect(visible, 17);

    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: MaterialsScreen(catalog: s)));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить все примеры'));
    await tester.pumpAndSettle();
    expect(
        find.text('Будет удалено $visible примеров. '
            'Вернуть их через интерфейс нельзя.'),
        findsOneWidget,
        reason: 'число в диалоге не равно числу видимых примеров');
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });
}
