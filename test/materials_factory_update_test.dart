// #160, часть B: заводские значения «эффективность_мин» доезжают до уже
// установленных приложений.
//
// Заводской справочник версии 2 несёт efficiencyMin у 17 записей. Рабочий
// файл как у пользователя 2.4.0–2.5.x (формат #116, есть ключ examples):
// baseVersion 1, примеры без efficiencyMin, плюс изменённый пример,
// пользовательская запись и скрытая заводская. Загрузка с новым ассетом —
// механизм #116 (_mergeFactory при factoryVersion > baseVersion):
// нетронутые примеры получают значения, остальное не трогается.
//
// Записи прежней версии берутся из ассета без ключа efficiencyMin —
// ровно то, что было в ассете версии 1 (часть B добавила только этот
// ключ и номер версии). Ожидаемые значения — литерал таблицы из #160.
//
// Известное ограничение (#185): рабочий файл старше #116 (≤ 2.3.0, без
// ключа examples) примеры по новому эталону не распознаёт — вне этого
// теста.
import 'dart:convert';
import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const factoryAssetPath = 'assets/materials_factory.json';

  // Решение координатора (#160, 30.09.2026).
  const table = <String, double?>{
    'М704': 13, 'М706': 18, 'М701': 15, 'М711': 99.5, 'М709': 17,
    'М707': 99.6, 'М717': 42.6, 'М718': 42.6, 'PTFE': 99.72,
    'Super Material GF0913': 78.8, 'М710': 7.3, 'М712': 17.8,
    'М721': 21.9, 'М714-1': 66, 'М713': 52.7, 'Арамид': 99.5,
    'PPS': 99.5, 'Ручной ввод': null,
  };
  const edited = 'М706'; // изменённый пример (вытеснен правкой, #116)
  const hidden = 'М709'; // скрытая заводская запись
  const own = 'Свой материал'; // пользовательская запись

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('factory_update_'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('обновление 2.4–2.5 → часть B: нетронутые примеры получают '
      'efficiencyMin, правки, свои и скрытые записи не тронуты', () async {
    final asset = jsonDecode(File(factoryAssetPath).readAsStringSync())
        as Map<String, dynamic>;
    // Записи прежней версии: без efficiencyMin.
    final oldItems = [
      for (final e in asset['items'] as List<dynamic>)
        Map<String, dynamic>.of(e as Map<String, dynamic>)
          ..remove('efficiencyMin'),
    ];
    final editedJson = Map<String, dynamic>.of(
        oldItems.firstWhere((e) => e['name'] == edited))
      ..['perm'] = 500;
    final ownJson = FilterMaterial(
            name: own, group: 'Свои', density: 250, t: 0.55, perm: 120)
        .toJson();
    final working = {
      'baseVersion': 1,
      'items': [
        for (final e in oldItems)
          if (e['name'] == edited)
            editedJson
          else if (e['name'] != hidden)
            e,
        ownJson,
      ],
      'hidden': [normalizeEntryName(hidden)],
      'examples': [
        for (final e in oldItems)
          if (e['name'] != edited && e['name'] != hidden)
            normalizeEntryName(e['name'] as String),
      ],
      'examplesRemoved': false,
    };
    final file = File('${dir.path}/materials.json')
      ..writeAsStringSync(jsonEncode(working));
    // Предусловие: в рабочем файле значений ещё нет.
    expect(file.readAsStringSync(), isNot(contains('efficiencyMin')));

    final store = CatalogStore<FilterMaterial>(
      factoryLoader: () async => File(factoryAssetPath).readAsStringSync(),
      workingFileLoader: () async => file,
      fromJson: FilterMaterial.fromJson,
      toJson: (m) => m.toJson(),
      nameOf: (m) => m.name,
    );
    await store.load();

    // Нетронутые примеры получили значения из таблицы и остались
    // примерами.
    for (final e in table.entries) {
      if (e.key == edited || e.key == hidden) continue;
      expect(store.find(e.key)?.efficiencyMin, e.value, reason: e.key);
      expect(store.isExample(e.key), isTrue, reason: e.key);
    }
    // Изменённый пример — НЕ получил, его правка на месте.
    expect(store.find(edited)!.efficiencyMin, isNull);
    expect(store.find(edited)!.perm, 500);
    expect(store.isExample(edited), isFalse);
    // Пользовательская запись не тронута.
    expect(store.find(own)!.toJson(), ownJson);
    // Скрытая осталась скрытой.
    expect(store.isHidden(hidden), isTrue);
    expect(store.find(hidden), isNull);
    // Версия подхвачена — и записана на диск.
    expect(store.baseVersion, 2);
    final saved =
        jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    expect(saved['baseVersion'], 2);
    expect('"efficiencyMin"'.allMatches(file.readAsStringSync()),
        hasLength(15), // 17 из таблицы − изменённый − скрытый
        reason: 'значения записаны в рабочий файл');
  });
}
