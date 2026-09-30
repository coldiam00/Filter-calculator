import 'dart:convert';
import 'dart:io';

import 'package:excel/excel.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/data/material_excel.dart';
import 'package:flutter_test/flutter_test.dart';

/// Тесты экспорта/импорта справочника материалов в Excel (#62).
///
/// Заводской слой — настоящий asset assets/materials_factory.json;
/// рабочий файл — во временном каталоге.
void main() {
  const factoryAssetPath = 'assets/materials_factory.json';

  Directory tempDir() =>
      Directory.systemTemp.createTempSync('materials_excel_test_');

  CatalogStore<FilterMaterial> makeStore(Directory dir) =>
      CatalogStore<FilterMaterial>(
        factoryLoader: () async => File(factoryAssetPath).readAsStringSync(),
        workingFileLoader: () async => File('${dir.path}/materials.json'),
        fromJson: FilterMaterial.fromJson,
        toJson: (m) => m.toJson(),
        nameOf: (m) => m.name,
      );

  /// Сравнение всех полей каталога (provenance намеренно исключён: метки
  /// ставит правило #159, их проверяет provenance_excel_materials_test).
  void expectSameCatalogFields(FilterMaterial a, FilterMaterial b) {
    expect(b.name, a.name);
    expect(b.group, a.group);
    expect(b.density, a.density);
    expect(b.t, a.t);
    expect(b.perm, a.perm);
    expect(b.tMax, a.tMax);
    expect(b.minParticle, a.minParticle);
    expect(b.efficiency, a.efficiency);
    expect(b.cleanClass, a.cleanClass);
    expect(b.chemResistant, a.chemResistant);
    expect(b.process, a.process);
    expect(b.hMax, a.hMax);
    expect(b.note, a.note);
  }

  /// Собрать .xlsx вручную из строк (для тестов парсинга).
  List<int> buildExcel(List<List<CellValue?>> rows) {
    final excel = Excel.createExcel();
    final sheet = excel[kMaterialExcelSheet];
    excel.delete('Sheet1');
    sheet.appendRow([for (final h in kMaterialExcelHeaders) TextCellValue(h)]);
    for (final r in rows) {
      sheet.appendRow(r);
    }
    return excel.encode()!;
  }

  List<CellValue?> row({
    String name = 'Тестовый',
    String group = '—',
    String density = '200',
    String t = '0,5',
    String perm = '150',
    String tMax = '',
    String minParticle = '—',
    String efficiency = '—',
    String cleanClass = '—',
    String chem = '—',
    String process = '',
    String hMax = '',
    String note = '',
  }) =>
      [
        TextCellValue(name),
        TextCellValue(group),
        TextCellValue(density),
        TextCellValue(t),
        TextCellValue(perm),
        tMax.isEmpty ? null : TextCellValue(tMax),
        TextCellValue(minParticle),
        TextCellValue(efficiency),
        TextCellValue(cleanClass),
        TextCellValue(chem),
        TextCellValue(process),
        hMax.isEmpty ? null : TextCellValue(hMax),
        note.isEmpty ? null : TextCellValue(note),
      ];

  group('круговой тест', () {
    test('экспорт заводского → импорт «заменить» = идентичный справочник',
        () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      final bytes = exportMaterialsExcel(store.allItems);

      final dir2 = tempDir();
      final store2 = makeStore(dir2);
      await store2.load();
      final preview = parseMaterialsExcel(bytes, store2);
      expect(preview.errors, isEmpty);
      expect(preview.totalRows, 18);
      await applyMaterialsExcelImport(
          store2, preview, MaterialImportMode.replace);

      expect(store2.allItems, hasLength(store.allItems.length));
      for (final a in store.allItems) {
        final b = store2.find(a.name);
        expect(b, isNotNull, reason: a.name);
        expectSameCatalogFields(a, b!);
      }
    });

    test('круговой тест для справочника с пользовательскими правками',
        () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      // Variant A: раньше update('М704') правил пример напрямую.
      // По #116 пример read-only → правка = вытеснение: remove + add.
      await store.remove('М704');
      await store.add(FilterMaterial(
          name: 'М704',
          group: 'Синтетика',
          density: 180,
          t: 0.46,
          perm: 300,
          note: 'правка'));
      await store.add(FilterMaterial(
          name: 'Свой материал',
          group: 'Свои',
          density: 250,
          t: 0.55,
          perm: 120,
          tMax: 130,
          chemResistant: true,
          hMax: 60,
          note: 'заметка'));
      await store.remove('М706'); // builtin → скрыть, в экспорт попадает
      final bytes = exportMaterialsExcel(store.allItems);

      final dir2 = tempDir();
      final store2 = makeStore(dir2);
      await store2.load();
      final preview = parseMaterialsExcel(bytes, store2);
      expect(preview.errors, isEmpty);
      await applyMaterialsExcelImport(
          store2, preview, MaterialImportMode.replace);

      expect(store2.allItems, hasLength(store.allItems.length));
      for (final a in store.allItems) {
        final b = store2.find(a.name);
        expect(b, isNotNull, reason: a.name);
        expectSameCatalogFields(a, b!);
      }
    });

    test('merge: совпавшая пользовательская запись обновляется на месте, '
        'без вытеснения', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      // Завести свою запись.
      await store.add(FilterMaterial(
          name: 'Свой материал',
          group: 'Свои',
          density: 250,
          t: 0.55,
          perm: 120));
      final before = store.items.length;

      // Импортировать файл со строкой того же имени.
      final bytes = buildExcel([
        row(name: 'Свой материал', perm: '999'),
      ]);
      final preview = parseMaterialsExcel(bytes, store);
      expect(preview.added, 0);
      expect(preview.updated, 1);

      await applyMaterialsExcelImport(
          store, preview, MaterialImportMode.merge);

      // Запись обновлена на месте, вытеснения не было, число не изменилось.
      expect(store.items.length, before);
      expect(store.find('Свой материал')!.perm, 999);
      expect(store.isExample('Свой материал'), isFalse);
    });

    test('неизменённый круг сохраняет метки и не помечает запись изменённой',
        () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      final bytes = exportMaterialsExcel(store.allItems);
      final preview = parseMaterialsExcel(bytes, store);
      await applyMaterialsExcelImport(store, preview, MaterialImportMode.merge);

      // Запись вернулась побайтно заводской (метки — тоже, #159), поэтому
      // «изменён относительно заводского» не горит. Правка → provisional —
      // provenance_excel_materials_test.dart, группа C.
      expect(store.isModified('М704'), isFalse);
      for (final f in kProvenanceFields) {
        expect(store.find('М704')!.provenance[f]!.tag,
            f == 'hMax' ? Provenance.fieldVerified : Provenance.passport,
            reason: f);
      }
    });
  });

  group('парсинг значений', () {
    test('числа с запятой и точкой', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      final bytes = buildExcel([
        row(name: 'Запятая', density: '200,5', t: '0,46', perm: '215'),
        row(name: 'Точка', density: '180', t: '0.46', perm: '215.5'),
      ]);
      final preview = parseMaterialsExcel(bytes, store);
      expect(preview.errors, isEmpty);
      expect(preview.items, hasLength(2));
      expect(preview.items[0].density, 200.5);
      expect(preview.items[0].t, 0.46);
      expect(preview.items[1].t, 0.46);
      expect(preview.items[1].perm, 215.5);
    });

    test('пустая ячейка опционального поля = null, обязательного = ошибка',
        () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      final bytes = buildExcel([
        row(name: 'Без опциональных'), // tMax/hMax/note пустые
        row(name: 'Без плотности', density: ''),
      ]);
      final preview = parseMaterialsExcel(bytes, store);

      expect(preview.items, hasLength(1));
      final ok = preview.items.single;
      expect(ok.name, 'Без опциональных');
      expect(ok.tMax, isNull);
      expect(ok.hMax, isNull);
      expect(ok.note, isNull);

      expect(preview.errors, hasLength(1));
      expect(preview.errors.single.row, 3);
      expect(preview.errors.single.reason, contains('Плотность'));
      expect(preview.errors.single.reason, contains('обязательное'));
    });

    test('хим. стойкость: Да/Нет/—/пусто, прочее — ошибка строки', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      final bytes = buildExcel([
        row(name: 'ХимДа', chem: 'Да'),
        row(name: 'ХимНет', chem: 'нет'),
        row(name: 'ХимПусто', chem: ''),
        row(name: 'ХимБитый', chem: 'возможно'),
      ]);
      final preview = parseMaterialsExcel(bytes, store);
      expect(preview.items, hasLength(3));
      expect(preview.items[0].chemResistant, isTrue);
      expect(preview.items[1].chemResistant, isFalse);
      expect(preview.items[2].chemResistant, isNull);
      expect(preview.errors.single.row, 5);
      expect(preview.errors.single.reason, contains('Хим. стойкость'));
    });
  });

  group('отчёт об ошибках', () {
    test('битая строка: номер и причина в отчёте', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      final bytes = buildExcel([
        row(name: 'Хороший1'),
        row(name: 'Плохой', t: 'не число!'),
        row(name: 'Плохой2', density: '5000'), // вне диапазона 0–2000
        row(name: 'Хороший2'),
      ]);
      final preview = parseMaterialsExcel(bytes, store);
      expect(preview.totalRows, 4);
      expect(preview.items, hasLength(2));

      expect(preview.errors.map((e) => e.row), containsAll([3, 4]));
      expect(
          preview.errors.firstWhere((e) => e.row == 3).reason,
          contains('не число'));
      expect(
          preview.errors.firstWhere((e) => e.row == 4).reason,
          contains('Плотность вне диапазона'));

      expect(
          () => applyMaterialsExcelImport(
              store, preview, MaterialImportMode.merge),
          throwsA(isA<ArgumentError>()));
    });

    test('не тот формат (другие заголовки) — FormatException', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      final excel = Excel.createExcel();
      excel['Лист1'].appendRow([TextCellValue('Не те колонки')]);
      final bytes = excel.encode()!;
      expect(() => parseMaterialsExcel(bytes, store),
          throwsA(isA<FormatException>()));
    });

    test('файл стандартного формата (сторонний писатель) парсится', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      // Фикстура — .xlsx стандартной разметки (sharedStrings, относительные
      // target), собранный НЕ пакетом excel: 2 валидные строки
      // (М704 perm=999, «Новый материал X») и 2 битые.
      final bytes =
          File('test/fixtures/materials_import_excelpkg_check.xlsx')
              .readAsBytesSync();
      final preview = parseMaterialsExcel(bytes, store);
      expect(preview.totalRows, 4);
      expect(preview.items, hasLength(2));
      expect(preview.items[0].name, 'М704');
      expect(preview.items[0].perm, 999);
      expect(preview.items[0].t, 0.46);
      expect(preview.errors.map((e) => e.row), containsAll([4, 5]));

      expect(
          () => applyMaterialsExcelImport(
              store, preview, MaterialImportMode.merge),
          throwsA(isA<ArgumentError>()));
    });
  });

  group('режимы применения', () {
    test('объединить: совпадающие обновляются, новые добавляются', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      final bytes = buildExcel([
        row(name: 'М704', perm: '999'), // обновление заводской
        row(name: 'Совсем новый', perm: '111'), // добавление
      ]);
      final preview = parseMaterialsExcel(bytes, store);
      expect(preview.added, 1);
      // Variant A: раньше updated был 1 (М704 обновлялся на месте).
      // По #116 М704 — пример, вытесняется: examplesEjected = 1, updated = 0.
      expect(preview.updated, 0);
      expect(preview.examplesEjected, 1);

      final removed = await applyMaterialsExcelImport(
          store, preview, MaterialImportMode.merge);
      expect(removed, 0);
      expect(store.items.length, 19);
      expect(store.find('М704')!.perm, 999);
      expect(store.find('Совсем новый')!.perm, 111);
      expect(store.isModified('М704'), isTrue);
    });

    test('заменить: справочник = файл, удалённые посчитаны', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      final bytes = buildExcel([
        row(name: 'М704', perm: '215'),
        row(name: 'Новый единственный'),
      ]);
      final preview = parseMaterialsExcel(bytes, store);
      // 18 заводских − 1 совпадающий (М704) = 17 будет удалено.
      expect(preview.removedOnReplace, 17);

      final removed = await applyMaterialsExcelImport(
          store, preview, MaterialImportMode.replace);
      expect(removed, 17);
      expect(store.allItems, hasLength(2));
      expect(store.find('М704'), isNotNull);
      expect(store.find('Новый единственный'), isNotNull);
      expect(store.find('М706'), isNull);
      // baseVersion сохранился (заводской слой не откатился).
      expect(
          store.baseVersion,
          (jsonDecode(File(factoryAssetPath).readAsStringSync())
              as Map<String, dynamic>)['version']);
    });

    test('дубль имени внутри файла — ошибка второй строки', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      final bytes = buildExcel([
        row(name: 'Дубль'),
        row(name: ' дубль '), // то же имя после нормализации
      ]);
      final preview = parseMaterialsExcel(bytes, store);
      expect(preview.items, hasLength(1));
      expect(preview.errors.single.row, 3);
      expect(preview.errors.single.reason, contains('уже есть'));
    });
  });

  group('формат файла', () {
    test('заголовки экспорта — фиксированные русские имена', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      final bytes = exportMaterialsExcel(store.allItems);
      final excel = Excel.decodeBytes(bytes);
      final sheet = excel.tables[kMaterialExcelSheet]!;
      final header =
          sheet.rows.first.map((c) => c?.value?.toString() ?? '').toList();
      expect(header, [
        ...kMaterialExcelHeaders,
        ...kMaterialExcelProvenanceHeaders.values,
        kMaterialExcelEfficiencyMinHeader,
      ]);
    });

    test('пустые строки в хвосте не считаются данными и ошибками', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      final bytes = buildExcel([
        row(name: 'Единственный'),
        [null, null, null],
        List<CellValue?>.filled(13, null),
      ]);
      final preview = parseMaterialsExcel(bytes, store);
      expect(preview.totalRows, 1);
      expect(preview.items, hasLength(1));
      expect(preview.errors, isEmpty);
    });
  });

  group('лист «Как заполнять» (#116)', () {
    test('второй лист: правила, диапазоны и одна строка-пример', () {
      final bytes = exportMaterialsExcel(const []);
      final excel = Excel.decodeBytes(bytes);
      // Первый лист — данные («Материалы»), второй — подсказка.
      expect(excel.tables.keys.toList(),
          [kMaterialExcelSheet, kMaterialExcelHelpSheet]);

      final help = excel.tables[kMaterialExcelHelpSheet]!;
      final text = help.rows
          .expand((r) => r.map((c) => c?.value?.toString() ?? ''))
          .join(' ');
      expect(text, contains('Обязательные колонки'));
      expect(text, contains('Да / Нет / —'));
      expect(text, contains('Жёсткие диапазоны'));
      expect(text, contains('H_max 0–500'));
      expect(text, contains('Типичные значения'));
      expect(text, contains('H_max 20–80'));
      // Одна заполненная строка-пример.
      expect(text, contains('Пример полотна'));
    });

    test('parseMaterialsExcel находит лист «Материалы» ПО ИМЕНИ, '
        'даже если он не первый в файле', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();

      // Файл, где «Как заполнять» идёт ПЕРВЫМ, а данные — вторым листом.
      final excel = Excel.createExcel();
      excel.delete('Sheet1');
      excel['Как заполнять'].appendRow([TextCellValue('вспомогательный')]);
      final data = excel[kMaterialExcelSheet];
      data.appendRow([for (final h in kMaterialExcelHeaders) TextCellValue(h)]);
      data.appendRow(row(name: 'Свой'));
      final bytes = excel.encode()!;

      final preview = parseMaterialsExcel(bytes, store);
      expect(preview.errors, isEmpty);
      expect(preview.items.single.name, 'Свой');
    });

    test('файл, выгруженный как шаблон, импортируется обратно без ошибок',
        () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();

      // Шаблон — ноль записей без метки: экспорт одной строки заголовков
      // + лист «Как заполнять».
      final bytes = exportMaterialsExcel(const []);
      final preview = parseMaterialsExcel(bytes, store);
      expect(preview.errors, isEmpty);
      expect(preview.totalRows, 0);
      expect(preview.items, isEmpty);
    });
  });

  group('целиком или ничего (#150)', () {
    test('applyMaterialsExcelImport бросает ArgumentError при ошибках строк',
        () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      final before = store.items.length;
      final bytes = buildExcel([
        row(name: 'Хороший'),
        row(name: 'Плохой', t: 'не число!'),
      ]);
      final preview = parseMaterialsExcel(bytes, store);
      expect(preview.errors, isNotEmpty);

      expect(
          () => applyMaterialsExcelImport(
              store, preview, MaterialImportMode.merge),
          throwsA(isA<ArgumentError>()));
      expect(
          () => applyMaterialsExcelImport(
              store, preview, MaterialImportMode.replace),
          throwsA(isA<ArgumentError>()));
      expect(store.items.length, before);
      expect(store.find('Хороший'), isNull);
    });
  });
}
