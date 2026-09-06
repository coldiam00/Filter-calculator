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
import 'package:filter_calculator/data/material_excel.dart';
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

  test('ПРОБА 1: реальный Excel-импорт «заменить» + обновление версии',
      () async {
    final dir = tempDir();
    final store = makeStore(dir);
    await store.load();
    expect(store.isExample('М704'), isTrue);

    // Справочник компании: две своих записи, наших имён нет.
    final own = [
      FilterMaterial(
          name: 'Полотно А', group: 'Свои', density: 250, t: 0.55, perm: 120),
      FilterMaterial(
          name: 'Полотно Б', group: 'Свои', density: 300, t: 0.60, perm: 140),
    ];
    final bytes = exportMaterialsExcel(own);
    final preview = parseMaterialsExcel(bytes, store);
    expect(preview.errors, isEmpty);
    await applyMaterialsExcelImport(
        store, preview, MaterialImportMode.replace);

    expect(store.find('М704'), isNull, reason: 'после замены наших записей нет');

    // Обновление приложения: заводская версия выросла.
    final v2 = jsonDecode(File(factoryAssetPath).readAsStringSync())
        as Map<String, dynamic>;
    v2['version'] = 2;
    final store2 = makeStore(dir, factoryJson: jsonEncode(v2));
    await store2.load();

    final back = store2.items.map((m) => m.name).where((n) => n == 'М704');
    expect(back, isEmpty,
        reason: 'ГЛАВНЫЙ СЛУЧАЙ ЗАДАЧИ: после замены справочника своим '
            'файлом наши примеры не должны возвращаться при обновлении. '
            'Записей в справочнике: ${store2.items.length}');
  });

  test('ПРОБА 2: removeAllExamples переживает перезагрузку', () async {
    final dir = tempDir();
    final store = makeStore(dir);
    await store.load();
    expect(store.isExample('М704'), isTrue);

    await store.removeAllExamples();
    expect(store.examplesRemoved, isTrue);

    final store2 = makeStore(dir);
    await store2.load();
    expect(store2.examplesRemoved, isTrue,
        reason: 'флаг «примеров здесь больше нет» должен быть записан на диск');
    expect(store2.isExample('М704'), isFalse,
        reason: 'после «удалить все примеры» М704 не пример');
  });

  group('#116 регрессия: replace → factory update → примеры возвращаются', () {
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

    test('removeAllExamples: удаляет примеры, ставит флаг', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();

      expect(store.examplesRemoved, isFalse);
      expect(store.isExample('М704'), isTrue);

      final changed = await store.removeAllExamples();
      expect(changed, isTrue);
      expect(store.examplesRemoved, isTrue);
      expect(store.isExample('М704'), isFalse);
      expect(store.isHidden('М704'), isFalse);
      expect(store.find('М704'), isNull);

      final exported = jsonDecode(store.exportJson()) as Map<String, dynamic>;
      final names = (exported['items'] as List<dynamic>)
          .map((e) => (e as Map<String, dynamic>)['name'] as String)
          .toSet();
      expect(names.contains('М704'), isFalse,
          reason: 'после «удалить все примеры» записи нет в рабочем файле');
    });

    test(
        'removeAllExamples → перезагрузка → обновление: примеры не возвращаются',
        () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      expect(store.isExample('М704'), isTrue);

      await store.removeAllExamples();

      // Обновление приложения: заводская версия выросла.
      final v2 = jsonDecode(File(factoryAssetPath).readAsStringSync())
          as Map<String, dynamic>;
      v2['version'] = 2;
      final store2 = makeStore(dir, factoryJson: jsonEncode(v2));
      await store2.load();

      expect(store2.find('М704'), isNull,
          reason: 'после «удалить все примеры» защиту несёт флаг '
              'examplesRemoved, а не _hidden: обновление не возвращает примеры');
      expect(store2.examplesRemoved, isTrue);
      expect(store2.items, isEmpty);
    });
  });
}
