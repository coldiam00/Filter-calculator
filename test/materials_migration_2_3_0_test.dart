// #185: миграция рабочего файла справочника материалов версии ≤ 2.3.0
// (до #116: нет ключа examples) при заводском эталоне, который с тех пор
// изменился (#160 B добавила efficiencyMin).
//
// Фикстура test/fixtures/materials_working_2_3_0.json — рабочий файл 2.3.0
// после первого запуска: exportJson() той версии ({baseVersion, items,
// hidden}), записи — ассет materials_factory.json из тега v2.3.0 как есть
// (version 1, без efficiencyMin). Текущий ассет — version 2: те же записи
// плюс efficiencyMin у 17 из 18 (у «Ручного ввода» ключа нет).
//
// (а) нетронутый файл 2.3.0 → все 18 заводских записей — примеры
//     (17 + «Ручной ввод»), обновление подтягивает efficiencyMin;
// (б) в таком файле запись изменена пользователем → примером не стала,
//     efficiencyMin не получила, правка сохранена.
import 'dart:convert';
import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const factoryAssetPath = 'assets/materials_factory.json';
  const fixturePath = 'test/fixtures/materials_working_2_3_0.json';

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('migration_230_'));
  tearDown(() => dir.deleteSync(recursive: true));

  File workingFile() => File('${dir.path}/materials.json');

  CatalogStore<FilterMaterial> makeStore() => CatalogStore<FilterMaterial>(
        factoryLoader: () async => File(factoryAssetPath).readAsStringSync(),
        workingFileLoader: () async => workingFile(),
        fromJson: FilterMaterial.fromJson,
        toJson: (m) => m.toJson(),
        nameOf: (m) => m.name,
      );

  Map<String, dynamic> fixture() =>
      jsonDecode(File(fixturePath).readAsStringSync()) as Map<String, dynamic>;

  /// Текущий ассет: имя → efficiencyMin (null — ключа нет).
  Map<String, double?> factoryEfficiencyMin() {
    final asset = jsonDecode(File(factoryAssetPath).readAsStringSync())
        as Map<String, dynamic>;
    return {
      for (final e in asset['items'] as List<dynamic>)
        (e as Map<String, dynamic>)['name'] as String:
            (e['efficiencyMin'] as num?)?.toDouble(),
    };
  }

  /// Изменить в фикстуре запись [name] и записать рабочий файл.
  void writeWorking(
      [String? name, void Function(Map<String, dynamic> item)? edit]) {
    final doc = fixture();
    if (name != null) {
      edit!((doc['items'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .firstWhere((e) => e['name'] == name));
    }
    workingFile().writeAsStringSync(jsonEncode(doc));
  }

  test(
      'предусловия: фикстура — формат 2.3.0, ассет — новее и с '
      'efficiencyMin', () {
    final doc = fixture();
    expect(doc.containsKey('examples'), isFalse);
    expect(doc['baseVersion'], 1);
    final items = (doc['items'] as List<dynamic>).cast<Map<String, dynamic>>();
    expect(items, hasLength(18));
    expect(items.where((e) => e.containsKey('efficiencyMin')), isEmpty);

    final asset = jsonDecode(File(factoryAssetPath).readAsStringSync())
        as Map<String, dynamic>;
    expect(asset['version'], greaterThan(1));
    final mins = factoryEfficiencyMin();
    expect(mins.keys.toSet(), items.map((e) => e['name']).toSet());
    expect(mins.values.whereType<double>(), hasLength(17));
    expect(mins['Ручной ввод'], isNull);
  });

  test(
      '(а) нетронутый файл 2.3.0: все заводские записи — примеры и '
      'получили efficiencyMin', () async {
    writeWorking();
    final store = makeStore();
    await store.load();

    final mins = factoryEfficiencyMin();
    expect(store.examplesRemoved, isFalse);
    expect(store.examplesCount, 18);
    for (final entry in mins.entries) {
      expect(store.isExample(entry.key), isTrue,
          reason: '«${entry.key}» не узнан примером');
      expect(store.find(entry.key)!.efficiencyMin, entry.value,
          reason: '«${entry.key}»: efficiencyMin не доехал');
      expect(store.isModified(entry.key), isFalse, reason: entry.key);
    }
    expect(store.isExample('Ручной ввод'), isTrue);

    // Миграция записана: формат #116, версия ассета.
    final saved =
        jsonDecode(workingFile().readAsStringSync()) as Map<String, dynamic>;
    expect((saved['examples'] as List<dynamic>), hasLength(18));
    expect(saved['baseVersion'], greaterThan(1));
  });

  // Правки пользователя: значение, null вместо значения, метка
  // достоверности. Каждая — отдельный файл.
  final edits = <String, void Function(Map<String, dynamic>)>{
    'perm 215 → 216': (e) => e['perm'] = 216,
    'tMax → null': (e) => e['tMax'] = null,
    'метка density: passport → provisional': (e) =>
        (e['provenance'] as Map<String, dynamic>)['density'] = 'provisional',
  };
  for (final edit in edits.entries) {
    test(
        '(б) файл 2.3.0, М704 изменён (${edit.key}): примером не стал, '
        'efficiencyMin не получил', () async {
      writeWorking('М704', edit.value);

      final store = makeStore();
      await store.load();

      expect(store.isExample('М704'), isFalse);
      final m = store.find('М704')!;
      expect(m.efficiencyMin, isNull,
          reason: 'изменённая запись не обновляется до заводской');
      expect(store.isModified('М704'), isTrue);
      // Правка сохранена как есть.
      final working = (jsonDecode(File(fixturePath).readAsStringSync())
          as Map<String, dynamic>)['items'] as List<dynamic>;
      final edited =
          Map<String, dynamic>.of(working.first as Map<String, dynamic>);
      edit.value(edited);
      expect(jsonEncode(m.toJson()),
          jsonEncode(FilterMaterial.fromJson(edited).toJson()));

      // Остальные 17 — примеры, как в (а).
      expect(store.examplesCount, 17);
      expect(store.isExample('М706'), isTrue);
      expect(store.find('М706')!.efficiencyMin, factoryEfficiencyMin()['М706']);
    });
  }
}
