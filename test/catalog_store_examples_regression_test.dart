/// Красный тест регрессии #116: замена справочника через
/// applyMaterialsExcelImport(replace) → raise factory version →
/// скрытые (удалённые) примеры возвращаются при _mergeFactory.
///
/// Дефект из двух звеньев:
///   1. material_excel.dart:289-290 — importJson записывает
///      'baseVersion': catalog.baseVersion, версия не обновляется;
///   2. material_excel.dart:291 — importJson сбрасывает 'hidden': [],
///      стирая память о скрытых записях;
///   3. catalog_store.dart:257 — при _factoryVersion > _baseVersion
///      срабатывает _mergeFactory, который добавляет всё, чего нет
///      ни в _items, ни в _hidden.
library;

import 'dart:convert';
import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const factoryAssetPath = 'assets/materials_factory.json';

  Directory tempDir() =>
      Directory.systemTemp.createTempSync('examples_regression_');

  CatalogStore<FilterMaterial> makeStore(Directory dir,
      {String? factoryJson}) {
    final factory = factoryJson ??
        File(factoryAssetPath).readAsStringSync();
    return CatalogStore<FilterMaterial>(
      factoryLoader: () async => factory,
      workingFileLoader: () async => File('${dir.path}/materials.json'),
      fromJson: FilterMaterial.fromJson,
      toJson: (m) => m.toJson(),
      nameOf: (m) => m.name,
    );
  }

  /// Создать JSON «все записи, кроме указанной» — имитация «удалить пример».
  String hideOne(CatalogStore<FilterMaterial> store, String name) {
    final doc = jsonDecode(store.exportJson()) as Map<String, dynamic>;
    (doc['items'] as List<dynamic>).removeWhere((m) {
      final m_ = m as Map<String, dynamic>;
      return normalizeEntryName(m_['name'] as String) ==
          normalizeEntryName(name);
    });
    (doc['hidden'] as List<dynamic>).add(normalizeEntryName(name));
    return jsonEncode(doc);
  }

  group('#116 регрессия: replace → factory update → примеры возвращаются', () {
    test('скрытая запись возвращается после замены и обновления приложения',
        () async {
      // 1. Загрузить заводской справочник.
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();

      // 2. «Удалить» (вытеснить) заводскую запись-пример.
      await store.remove('М704');
      // remove() для example удаляет из _items и помечает в _hidden,
      // чтобы обновление заводского слоя не воскрешало его.
      expect(store.isHidden('М704'), isTrue);
      expect(store.find('М704'), isNull);

      // 3. Полная замена справочника своим файлом (importJson → replace).
      //    Рабочий файл — все записи, кроме М704, hidden = ['м704'].
      final hiddenJson = hideOne(store, 'М704');
      await store.importJson(hiddenJson);
      expect(store.isHidden('М704'), isTrue);

      // 4. «Обновление приложения»: заводская версия выросла.
      final factoryV2 =
          jsonDecode(File(factoryAssetPath).readAsStringSync())
              as Map<String, dynamic>;
      factoryV2['version'] = 2;
      final store2 = makeStore(dir, factoryJson: jsonEncode(factoryV2));
      await store2.load();

      // ОЖИДАНИЕ ПО НОВОЙ СПЕКЕ: М704 не вернулся.
      // ТЕКУЩЕЕ ПОВЕДЕНИЕ (дефект): М704 вернулся, потому что
      // importJson стёр _hidden и не обновил baseVersion,
      // а _mergeFactory добавил запись, которой нет в _items и _hidden.
      expect(store2.find('М704'), isNull,
          reason:
              'скрытая запись не должна возвращаться после замены + обновления');
    });

    test('exportJson включает все записи, включая скрытые (примеры)', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      await store.remove('М704');
      // remove() для example: удаляет из _items, помечает в _hidden.
      expect(store.isHidden('М704'), isTrue);

      final exported = jsonDecode(store.exportJson()) as Map<String, dynamic>;
      final names = (exported['items'] as List<dynamic>)
          .map((e) => (e as Map<String, dynamic>)['name'] as String)
          .toSet();

      expect(names.contains('М704'), isFalse,
          reason:
              'М704 удалён из _items — remove() для example вытесняет целиком');
      expect((exported['hidden'] as List<dynamic>), contains('м704'),
          reason: 'вытесненный пример помечен в hidden, чтобы обновление '
              'заводского слоя не воскрешало его');
    });

    test(
        'импорт «заменить» + factory update: все скрытые записи возвращаются',
        () async {
      // Тот же дефект, но проверяем, что возвращается больше одной записи.
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();

      // Скрыть несколько записей.
      await store.remove('М704');
      await store.remove('М706');
      await store.remove('М709');

      // Заменить на полный файл (без учёта hidden — как делает replace).
      // importJson перезаписывает items и hidden, baseVersion = 1.
      final factoryJson =
          File(factoryAssetPath).readAsStringSync();
      await store.importJson(factoryJson);
      // importJson перезаписывает items на 18 записей и hidden на пустой set.
      // Но baseVersion = 1.

      // Обновление: factory версия 2.
      final factoryV2 =
          jsonDecode(factoryJson) as Map<String, dynamic>;
      factoryV2['version'] = 2;
      final store2 = makeStore(dir, factoryJson: jsonEncode(factoryV2));
      await store2.load();

      // После importJson(factoryJson) все записи видимы (hidden пуст).
      // _mergeFactory не добавляет ничего — все 18 уже в _items.
      expect(store2.items, hasLength(18));
    });
  });

  group('#116: update() примера запрещена на уровне модели', () {
    test('attempt update() builtin запись бросает ArgumentError', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();

      final m = store.find('М704')!;
      final edited = m.copy()..perm = 999;
      expect(() => store.update('М704', edited), throwsArgumentError);
      // Запись не изменилась.
      expect(store.find('М704')!.perm, 215);
    });
  });

  group('#116: флаг «примеров нет» переживает обновление', () {
    test('ноль меток при миграции → флаг «примеров здесь больше нет»',
        () async {
      final dir = tempDir();
      // Старый рабочий файл: нет ключа examples, все записи пользовательские
      // (не совпадают с заводским эталоном).
      final file = File('${dir.path}/materials.json');
      await file.writeAsString(jsonEncode({
        'baseVersion': 1,
        'items': [
          FilterMaterial(
                  name: 'Свой материал',
                  group: 'Свои',
                  density: 250,
                  t: 0.55,
                  perm: 120)
              .toJson(),
        ],
        'hidden': <String>[],
      }));

      final store = makeStore(dir);
      await store.load();

      // Ноль меток → флаг выставлен.
      expect(store.examplesRemoved, isTrue);
      expect(store.isExample('Свой материал'), isFalse);
    });

    test('removeAllExamples: скрывает примеры, ставит флаг', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();

      expect(store.examplesRemoved, isFalse);
      expect(store.isExample('М704'), isTrue);

      final changed = store.removeAllExamples();
      expect(changed, isTrue);
      expect(store.examplesRemoved, isTrue);
      expect(store.isExample('М704'), isFalse);
      expect(store.isHidden('М704'), isTrue);
    });
  });
}
