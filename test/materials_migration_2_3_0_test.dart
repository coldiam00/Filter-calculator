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
//     efficiencyMin не получила, правка сохранена;
// (в) запись удалена пользователем (имя в hidden): нетронутая — как после
//     удаления примера в 2.6.0 (не в списке, не в экспорте, не пример),
//     изменённая — правка сохранена, скрыта;
// (г) своя запись пользователя — как есть, не пример.
import 'dart:convert';
import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/data/material_excel.dart';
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

  /// Рабочий файл из фикстуры с правкой всего документа.
  void writeWorkingDoc(void Function(Map<String, dynamic> doc) edit) {
    final doc = fixture();
    edit(doc);
    workingFile().writeAsStringSync(jsonEncode(doc));
  }

  /// Обновление заводского слоя ещё раз (version + 1) — повторная загрузка.
  Future<CatalogStore<FilterMaterial>> reloadWithNewerFactory() async {
    final v = jsonDecode(File(factoryAssetPath).readAsStringSync())
        as Map<String, dynamic>;
    v['version'] = (v['version'] as int) + 1;
    final store = CatalogStore<FilterMaterial>(
      factoryLoader: () async => jsonEncode(v),
      workingFileLoader: () async => workingFile(),
      fromJson: FilterMaterial.fromJson,
      toJson: (m) => m.toJson(),
      nameOf: (m) => m.name,
    );
    await store.load();
    return store;
  }

  List<String> names(List<FilterMaterial> items) =>
      [for (final m in items) m.name];

  // (в) Пользователь удалил заводской материал в 2.3.0. Так 2.3.0 и
  // писала файл: remove() заводской записи только добавлял имя
  // (нормализованное) в hidden, запись оставалась в items
  // (v2.3.0 catalog_store.dart:348). Миграция повторяет remove() текущей
  // версии: нетронутая запись уходит из списка (надгробие остаётся),
  // изменённая остаётся скрытой с правкой.

  /// Имена записей, которые уходят наружу: JSON «поделиться» и Excel.
  /// Excel — фильтр с места вызова (materials_screen.dart, _exportExcel:
  /// allItems без примеров), файл собирается и читается обратно.
  ({List<String> full, List<String> share, List<String> excel}) exported(
      CatalogStore<FilterMaterial> store) {
    final full = [
      for (final e in (jsonDecode(store.exportJson())
          as Map<String, dynamic>)['items'] as List<dynamic>)
        (e as Map<String, dynamic>)['name'] as String,
    ];
    final share = [
      for (final e in (jsonDecode(store.exportJsonForShare())
          as Map<String, dynamic>)['items'] as List<dynamic>)
        (e as Map<String, dynamic>)['name'] as String,
    ];
    final own = store.allItems.where((m) => !store.isExample(m.name)).toList();
    final preview = parseMaterialsExcel(exportMaterialsExcel(own), store);
    expect(preview.errors, isEmpty);
    return (full: full, share: share, excel: names(preview.items));
  }

  test(
      '(в1) файл 2.3.0, нетронутая М709 удалена пользователем (в items и в '
      'hidden): после миграции и обновления её нет ни в списке, ни в '
      'экспорте, не пример; resetToFactory возвращает её примером', () async {
    writeWorkingDoc((doc) => doc['hidden'] = [normalizeEntryName('М709')]);

    final first = makeStore();
    await first.load();
    final second = await reloadWithNewerFactory();
    for (final store in [first, second]) {
      expect(names(store.items), isNot(contains('М709')));
      expect(names(store.allItems), isNot(contains('М709')),
          reason: 'нетронутая удалённая запись осталась во внутреннем '
              'списке — в 2.6.0 удалённый пример из него убирается');
      expect(store.allItems, hasLength(17));
      expect(store.isHidden('М709'), isTrue);
      expect(store.isExample('М709'), isFalse);
      expect(store.examplesCount, 17);
      final out = exported(store);
      expect(out.full, isNot(contains('М709')),
          reason: 'удалённая запись осталась в полном экспорте');
      expect(out.share, isNot(contains('М709')),
          reason: 'удалённая запись ушла в «Поделиться»');
      expect(out.excel, isNot(contains('М709')),
          reason: 'удалённая запись ушла в Excel');
    }
    // Надгробие записано в файл.
    final saved =
        jsonDecode(workingFile().readAsStringSync()) as Map<String, dynamic>;
    expect(saved['hidden'], contains(normalizeEntryName('М709')));

    // Явный возврат заводского образца: видна, пример, значение из ассета.
    await second.resetToFactory('М709');
    expect(names(second.items), contains('М709'));
    expect(second.isHidden('М709'), isFalse);
    expect(second.isExample('М709'), isTrue);
    expect(second.find('М709')!.efficiencyMin, isNotNull);
    expect(second.find('М709')!.efficiencyMin, factoryEfficiencyMin()['М709']);
  });

  test(
      '(в3) файл 2.3.0, М709 изменена, потом удалена: правка сохранена, '
      'скрыта, не пример, в экспорт попадает', () async {
    writeWorkingDoc((doc) {
      doc['hidden'] = [normalizeEntryName('М709')];
      (doc['items'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .firstWhere((e) => e['name'] == 'М709')['perm'] = 216;
    });

    final first = makeStore();
    await first.load();
    final second = await reloadWithNewerFactory();
    for (final store in [first, second]) {
      expect(names(store.items), isNot(contains('М709')));
      expect(names(store.allItems).where((n) => n == 'М709'), hasLength(1),
          reason: 'изменённая скрытая запись должна остаться');
      expect(store.find('М709')!.perm, 216, reason: 'правка потеряна');
      expect(store.find('М709')!.efficiencyMin, isNull);
      expect(store.isHidden('М709'), isTrue);
      expect(store.isExample('М709'), isFalse);
      expect(store.examplesCount, 17);
      final out = exported(store);
      expect(out.full, contains('М709'));
      expect(out.share, contains('М709'));
      expect(out.excel, contains('М709'));
    }
  });

  test(
      '(в2) файл 2.3.0, имя М709 в hidden, записи в items нет: не вернулась '
      'ни в items, ни в allItems и примером не стала', () async {
    writeWorkingDoc((doc) {
      doc['hidden'] = [normalizeEntryName('М709')];
      (doc['items'] as List<dynamic>)
          .removeWhere((e) => (e as Map<String, dynamic>)['name'] == 'М709');
    });

    final first = makeStore();
    await first.load();
    for (final store in [first, await reloadWithNewerFactory()]) {
      expect(names(store.items), isNot(contains('М709')));
      expect(names(store.allItems), isNot(contains('М709')),
          reason: 'скрытая запись вернулась во внутренний список (#187)');
      expect(store.isExample('М709'), isFalse);
      expect(store.isHidden('М709'), isTrue);
      expect(store.examplesCount, 17);
    }
  });

  test(
      '(г) файл 2.3.0 со своей записью пользователя: осталась как есть, '
      'не пример', () async {
    final own = FilterMaterial(
        name: 'Свой материал', group: 'Свои', density: 250, t: 0.55, perm: 120);
    writeWorkingDoc((doc) => (doc['items'] as List<dynamic>).add(own.toJson()));

    final store = makeStore();
    await store.load();

    expect(store.isExample('Свой материал'), isFalse);
    expect(store.isBuiltin('Свой материал'), isFalse);
    expect(jsonEncode(store.find('Свой материал')!.toJson()),
        jsonEncode(own.toJson()));
    expect(names(store.items), contains('Свой материал'));
    // Заводские — по-прежнему примеры (как в (а)).
    expect(store.examplesCount, 18);
  });
}
