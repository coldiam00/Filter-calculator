import 'dart:convert';
import 'dart:io';

import 'package:excel/excel.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/dust.dart';
import 'package:filter_calculator/data/dust_excel.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/data/xlsx_io.dart';
import 'package:flutter_test/flutter_test.dart';

/// Тесты экспорта/импорта справочника пыли в Excel (#122).
///
/// Заводской слой — настоящий asset assets/dust_factory.json;
/// рабочий файл — во временном каталоге.
void main() {
  const factoryAssetPath = 'assets/dust_factory.json';

  Directory tempDir() =>
      Directory.systemTemp.createTempSync('dust_excel_test_');

  CatalogStore<DustType> makeStore(Directory dir, {String? factoryJson}) =>
      CatalogStore<DustType>(
        factoryLoader: () async =>
            factoryJson ?? File(factoryAssetPath).readAsStringSync(),
        workingFileLoader: () async => File('${dir.path}/dust.json'),
        fromJson: DustType.fromJson,
        toJson: (d) => d.toJson(),
        nameOf: (d) => d.name,
      );

  /// Сравнение всех полей записи. Provenance сравнивается ОТДЕЛЬНО в тестах
  /// про метку: её ставит правило #159 (resolveDustProvenance), и молчаливое
  /// «все поля совпали» эту половину контракта не проверяет.
  void expectSameDustFields(DustType a, DustType b) {
    expect(b.name, a.name);
    expect(b.character, a.character);
    expect(b.vNorm, a.vNorm);
    expect(b.note, a.note);
  }

  /// Собрать .xlsx вручную из строк (для тестов парсинга).
  List<int> buildExcel(List<List<CellValue?>> rows, {String? sheetFirst}) {
    final excel = Excel.createExcel();
    excel.delete('Sheet1');
    if (sheetFirst != null) {
      excel[sheetFirst].appendRow([TextCellValue('вспомогательный')]);
    }
    final sheet = excel[kDustExcelSheet];
    sheet.appendRow([for (final h in kDustExcelHeaders) TextCellValue(h)]);
    for (final r in rows) {
      sheet.appendRow(r);
    }
    return excel.encode()!;
  }

  List<CellValue?> row({
    String name = 'Тестовая пыль',
    String character = '—',
    String vNorm = '0,5',
    String note = '',
  }) =>
      [
        TextCellValue(name),
        TextCellValue(character),
        TextCellValue(vNorm),
        note.isEmpty ? null : TextCellValue(note),
      ];

  group('круговой тест', () {
    test('экспорт заводского → импорт «заменить» = идентичный справочник, '
        'включая пустые поля и «—»', () async {
      final store = makeStore(tempDir());
      await store.load();
      // Пишем в справочник то, на чём круговой тест может сломаться молча:
      // характер-прочерк, пустое примечание, примечание-прочерк.
      await store.add(DustType(
          name: 'Своя пыль', character: '—', vNorm: 0.8, note: null));
      await store.add(DustType(
          name: 'Своя пыль 2', character: 'Мелкая', vNorm: 1.5, note: '—'));

      final bytes = exportDustExcel(store.allItems);

      final store2 = makeStore(tempDir());
      await store2.load();
      final preview = parseDustExcel(bytes, store2);
      expect(preview.errors, isEmpty);
      expect(preview.totalRows, store.allItems.length);
      await applyDustExcelImport(store2, preview, DustImportMode.replace);

      expect(store2.allItems, hasLength(store.allItems.length));
      for (final a in store.allItems) {
        final b = store2.find(a.name);
        expect(b, isNotNull, reason: a.name);
        expectSameDustFields(a, b!);
      }
      // Проверки «включая пустые и «—»» — отдельно, а не «все поля совпали».
      expect(store2.find('Своя пыль')!.character, '—');
      expect(store2.find('Своя пыль')!.note, isNull);
      expect(store2.find('Своя пыль 2')!.note, '—');
    });

    test('круговой тест для справочника с правками и скрытой записью',
        () async {
      final store = makeStore(tempDir());
      await store.load();
      // Правка записи-примера = вытеснение (#116): remove + add.
      await store.remove('Ручная сварка');
      await store.add(DustType(
          name: 'Ручная сварка',
          character: 'Смешанная',
          vNorm: 0.95,
          note: 'правка'));
      await store.remove('Ручной ввод'); // заводская → скрыть
      final bytes = exportDustExcel(store.allItems);

      final store2 = makeStore(tempDir());
      await store2.load();
      final preview = parseDustExcel(bytes, store2);
      expect(preview.errors, isEmpty);
      await applyDustExcelImport(store2, preview, DustImportMode.replace);

      expect(store2.allItems, hasLength(store.allItems.length));
      for (final a in store.allItems) {
        final b = store2.find(a.name);
        expect(b, isNotNull, reason: a.name);
        expectSameDustFields(a, b!);
      }
    });

    test('метка достоверности после импорта — provisional для обновлённой '
        '(норма изменена), null для новой без колонки метки', () async {
      final store = makeStore(tempDir());
      await store.load();
      // Существующая запись с «паспортной» меткой: импорт обязан её сбросить.
      await store.add(DustType(
        name: 'Своя пыль',
        character: 'Мелкая',
        vNorm: 1.0,
        provenance: const ProvenanceMark(Provenance.passport),
      ));
      expect(store.find('Своя пыль')!.provenance!.tag, Provenance.passport);

      final bytes = buildExcel([
        row(name: 'Своя пыль', vNorm: '1,1'), // обновление
        row(name: 'Новая пыль', vNorm: '0,7'), // добавление
      ]);
      final preview = parseDustExcel(bytes, store);
      expect(preview.errors, isEmpty);
      expect(preview.updated, 1);
      expect(preview.added, 1);
      await applyDustExcelImport(store, preview, DustImportMode.merge);

      expect(store.find('Своя пыль')!.provenance!.tag, Provenance.provisional);
      expect(store.find('Новая пыль')!.provenance, isNull);
      // Метка не просто provisional «по умолчанию»: паспортной она не стала.
      expect(store.find('Своя пыль')!.provenance!.tag,
          isNot(Provenance.passport));
    });
  });

  group('режимы применения', () {
    test('объединить: совпадающие обновляются, новые добавляются', () async {
      final store = makeStore(tempDir());
      await store.load();
      await store.add(DustType(
          name: 'Своя пыль', character: 'Мелкая', vNorm: 1.0));
      final bytes = buildExcel([
        row(name: 'Своя пыль', vNorm: '0,9'),
        row(name: 'Совсем новая', vNorm: '1,4'),
      ]);
      final preview = parseDustExcel(bytes, store);
      expect(preview.added, 1);
      expect(preview.updated, 1);
      expect(preview.examplesEjected, 0);

      final removed = await applyDustExcelImport(
          store, preview, DustImportMode.merge);
      expect(removed, 0);
      expect(store.find('Своя пыль')!.vNorm, 0.9);
      expect(store.find('Совсем новая')!.vNorm, 1.4);
      expect(store.isExample('Своя пыль'), isFalse);
    });

    test('объединить поверх записи-примера: пример вытесняется, '
        'создаётся пользовательская запись (вариант D)', () async {
      final store = makeStore(tempDir());
      await store.load();
      expect(store.isExample('Ручная сварка'), isTrue);
      final before = store.items.length;

      final bytes = buildExcel([
        row(name: 'Ручная сварка', character: 'Смешанная', vNorm: '0,95'),
      ]);
      final preview = parseDustExcel(bytes, store);
      expect(preview.updated, 0);
      expect(preview.examplesEjected, 1);
      expect(preview.added, 0);

      await applyDustExcelImport(store, preview, DustImportMode.merge);

      expect(store.items.length, before); // вытеснение, не добавление
      expect(store.find('Ручная сварка')!.vNorm, 0.95);
      expect(store.isExample('Ручная сварка'), isFalse);
      expect(store.isModified('Ручная сварка'), isTrue);
    });

    test('пример вытесняется только после проверки сериализуемости: '
        'несериализуемая запись не оставляет справочник наполовину '
        'изменённым', () async {
      final store = makeStore(tempDir());
      await store.load();
      expect(store.isExample('Ручная сварка'), isTrue);
      // Предпросмотр собран вручную: такой записи в файле быть не может
      // (валидатор ловит NaN), но защита обязана стоять на пути применения.
      final bad = DustType(
          name: 'Ручная сварка', character: '—', vNorm: double.nan);
      final preview = DustExcelPreview(
        items: [bad],
        errors: const [],
        totalRows: 1,
        added: 0,
        updated: 0,
        examplesEjected: 1,
        removedOnReplace: 0,
      );

      await expectLater(
          applyDustExcelImport(store, preview, DustImportMode.merge),
          throwsA(isA<ArgumentError>()));
      // Пример на месте: проверка сериализуемости прошла ДО удаления.
      expect(store.find('Ручная сварка'), isNotNull);
      expect(store.isExample('Ручная сварка'), isTrue);
      expect(store.find('Ручная сварка')!.vNorm, 0.9);
    });

    test('заменить: справочник = файл, удалённые посчитаны', () async {
      final store = makeStore(tempDir());
      await store.load();
      final bytes = buildExcel([
        row(name: 'Ручная сварка', vNorm: '0,9'),
        row(name: 'Единственная', vNorm: '1,1'),
      ]);
      final preview = parseDustExcel(bytes, store);
      // 13 заводских − 1 совпадающий = 12 будет удалено.
      expect(preview.removedOnReplace, 12);

      final removed = await applyDustExcelImport(
          store, preview, DustImportMode.replace);
      expect(removed, 12);
      expect(store.allItems, hasLength(2));
      expect(store.find('Единственная'), isNotNull);
      expect(store.find('Порошковая окраска'), isNull);
      expect(store.baseVersion, 1); // заводской слой не откатился
    });

    test('заменить не воскрешает ни скрытые записи, ни примеры — '
        'в том числе при подъёме заводской версии', () async {
      final dir = tempDir();
      final store = makeStore(dir);
      await store.load();
      // Скрываем заводскую запись и «прячем» примеры за заменой.
      await store.remove('Ручной ввод');
      expect(store.isHidden('Ручной ввод'), isTrue);

      final bytes = buildExcel([row(name: 'Только моя', vNorm: '1,0')]);
      final preview = parseDustExcel(bytes, store);
      await applyDustExcelImport(store, preview, DustImportMode.replace);

      // Состояние сразу после замены.
      expect(store.isHidden('Ручной ввод'), isFalse);
      expect(store.hasExamples, isFalse);
      expect(store.examplesRemoved, isTrue);
      expect(store.allItems, hasLength(1));

      // Подъём заводской версии (обновление приложения): скрытые записи и
      // примеры не возвращаются, новый заводской образец тоже не подмешивается
      // — «справочник теперь мой».
      final factoryDoc = jsonDecode(File(factoryAssetPath).readAsStringSync())
          as Map<String, dynamic>;
      factoryDoc['version'] = 2;
      (factoryDoc['items'] as List<dynamic>).add({
        'name': 'Новая заводская пыль',
        'character': 'Мелкая',
        'vNorm': 1.3,
        'provenance': 'provisional',
      });

      final store2 =
          makeStore(dir, factoryJson: jsonEncode(factoryDoc));
      await store2.load();
      expect(store2.find('Новая заводская пыль'), isNull);
      expect(store2.find('Ручной ввод'), isNull);
      expect(store2.find('Порошковая окраска'), isNull);
      expect(store2.allItems, hasLength(1));
      expect(store2.hasExamples, isFalse);
      expect(store2.examplesRemoved, isTrue);
    });
  });

  group('отчёт об ошибках', () {
    test('битая строка: номер и причина в отчёте, остальные разобраны',
        () async {
      final store = makeStore(tempDir());
      await store.load();
      final bytes = buildExcel([
        row(name: 'Хорошая1', vNorm: '0,5'),
        row(name: 'Плохая', vNorm: 'не число'),
        row(name: 'Хорошая2', vNorm: '1,5'),
      ]);
      final preview = parseDustExcel(bytes, store);
      expect(preview.totalRows, 3);
      expect(preview.items, hasLength(2));
      expect(preview.errors, hasLength(1));
      expect(preview.errors.single.row, 3);
      expect(preview.errors.single.reason, contains('v_норма'));
      expect(preview.errors.single.reason, contains('не число'));
    });

    test('файл с битой строкой не применяется частично: либо весь импорт, '
        'либо ничего', () async {
      final store = makeStore(tempDir());
      await store.load();
      final before = store.items.length;
      final bytes = buildExcel([
        row(name: 'Хорошая1', vNorm: '0,5'),
        row(name: 'Плохая', vNorm: '7'), // вне диапазона
        row(name: 'Хорошая2', vNorm: '1,5'),
      ]);
      final preview = parseDustExcel(bytes, store);
      expect(preview.items, hasLength(2)); // валидные строки разобраны
      expect(preview.errors, hasLength(1)); // и битая тоже названа

      // Применение «объединить» с ошибками — отказ, справочник не тронут.
      await expectLater(
          applyDustExcelImport(store, preview, DustImportMode.merge),
          throwsArgumentError);
      expect(store.items, hasLength(before));
      expect(store.find('Хорошая1'), isNull);
      expect(store.find('Хорошая2'), isNull);

      // И «заменить» — тот же отказ: ни одной записи файла не применилось.
      await expectLater(
          applyDustExcelImport(store, preview, DustImportMode.replace),
          throwsArgumentError);
      expect(store.items, hasLength(before));
      expect(store.find('Порошковая окраска'), isNotNull);
    });

    test('дубль имени внутри файла — ошибка строки; совпадение '
        'со справочником — не ошибка', () async {
      final store = makeStore(tempDir());
      await store.load();
      final bytes = buildExcel([
        row(name: 'Дубль', vNorm: '0,5'),
        row(name: ' дубль ', vNorm: '0,6'), // то же имя после нормализации
        row(name: 'Порошковая окраска', vNorm: '1,0'), // есть в справочнике
      ]);
      final preview = parseDustExcel(bytes, store);
      expect(preview.items, hasLength(2));
      expect(preview.errors.single.row, 3);
      expect(preview.errors.single.reason, contains('уже есть в справочнике'));
      // Совпадение со справочником — не ошибка, а вытеснение примера.
      expect(preview.examplesEjected, 1);
    });

    test('норма вне 0.2–3.0 отклоняется с внятным текстом', () async {
      final store = makeStore(tempDir());
      await store.load();
      final bytes = buildExcel([
        row(name: 'Слишком тихо', vNorm: '0,1'),
        row(name: 'Слишком быстро', vNorm: '3,5'),
        row(name: 'Граница снизу', vNorm: '0,2'),
        row(name: 'Граница сверху', vNorm: '3.0'),
      ]);
      final preview = parseDustExcel(bytes, store);
      expect(preview.items.map((d) => d.name), ['Граница снизу', 'Граница сверху']);
      expect(preview.errors.map((e) => e.row), [2, 3]);
      for (final e in preview.errors) {
        expect(e.reason, contains('вне диапазона 0.2–3.0 м/мин'));
      }
    });

    test('NaN и бесконечность отклоняются, а не портят справочник', () async {
      final store = makeStore(tempDir());
      await store.load();
      final bytes = buildExcel([
        row(name: 'Ноль на ноль', vNorm: 'NaN'),
        row(name: 'Бесконечность', vNorm: 'Infinity'),
      ]);
      final preview = parseDustExcel(bytes, store);
      expect(preview.items, isEmpty);
      expect(preview.errors, hasLength(2));
      for (final e in preview.errors) {
        expect(e.reason, contains('нечисловое значение'));
      }
    });

    test('пустое имя и пустая норма — ошибки с текстом валидатора', () async {
      final store = makeStore(tempDir());
      await store.load();
      final bytes = buildExcel([
        row(name: '', vNorm: '1,0'),
        row(name: 'Без нормы', vNorm: ''),
      ]);
      final preview = parseDustExcel(bytes, store);
      expect(preview.items, isEmpty);
      expect(preview.errors.map((e) => e.row), [2, 3]);
      expect(preview.errors[0].reason, contains('Укажите название типа пыли'));
      expect(preview.errors[1].reason, contains('обязательное поле пустое'));
    });
  });

  group('формат файла', () {
    test('заголовки экспорта несут единицы измерения, а не имена полей',
        () async {
      final bytes = exportDustExcel(const []);
      final excel = Excel.decodeBytes(bytes);
      final sheet = excel.tables[kDustExcelSheet]!;
      final header =
          sheet.rows.first.map((c) => c?.value?.toString() ?? '').toList();
      expect(header, [...kDustExcelHeaders, kDustExcelProvenanceHeader]);
      expect(header[2], contains('м/мин'));
      expect(header, isNot(contains('vNorm')));
    });

    test('чужие заголовки — FormatException с указанием колонки и того, '
        'что в ней оказалось', () async {
      final excel = Excel.createExcel();
      excel.delete('Sheet1');
      final sheet = excel[kDustExcelSheet];
      sheet.appendRow([
        TextCellValue('name'),
        TextCellValue('character'),
        TextCellValue('vNorm'),
        TextCellValue('note'),
      ]);
      expect(
          () => parseDustExcel(excel.encode()!, makeStore(tempDir())),
          throwsA(predicate((e) =>
              e is FormatException &&
              e.message.contains('колонка 1') &&
              e.message.contains('name') &&
              e.message.contains(kDustExcelHeaders[0]))));
    });

    test('нет листа «Пыль» — FormatException, а не чужая ошибка', () async {
      final excel = Excel.createExcel();
      excel['Как заполнять'].appendRow([TextCellValue('подсказка')]);
      expect(() => parseDustExcel(excel.encode()!, makeStore(tempDir())),
          throwsA(isA<FormatException>()));
    });

    test('лист ищется ПО ИМЕНИ: второй лист впереди импорт не ломает',
        () async {
      final store = makeStore(tempDir());
      await store.load();
      final bytes =
          buildExcel([row(name: 'Своя', vNorm: '1,0')], sheetFirst: 'Как заполнять');
      final preview = parseDustExcel(bytes, store);
      expect(preview.errors, isEmpty);
      expect(preview.items.single.name, 'Своя');
    });

    test('пустые строки в хвосте не считаются данными и ошибками', () async {
      final store = makeStore(tempDir());
      await store.load();
      final bytes = buildExcel([
        row(name: 'Единственная', vNorm: '1,0'),
        [null, null, null, null],
        List<CellValue?>.filled(4, null),
      ]);
      final preview = parseDustExcel(bytes, store);
      expect(preview.totalRows, 1);
      expect(preview.items, hasLength(1));
      expect(preview.errors, isEmpty);
    });

    test('лист «Как заполнять»: обязательные колонки, жёсткий диапазон '
        'и одна строка-пример', () {
      final bytes = exportDustExcel(const []);
      final excel = Excel.decodeBytes(bytes);
      expect(excel.tables.keys.toList(),
          [kDustExcelSheet, kDustExcelHelpSheet]);

      final help = excel.tables[kDustExcelHelpSheet]!;
      final text = help.rows
          .expand((r) => r.map((c) => c?.value?.toString() ?? ''))
          .join(' ');
      expect(text, contains('Обязательные колонки'));
      expect(text, contains('0.2–3.0 м/мин'));
      expect(text, contains('Пример процесса'));
      // Мягких («типичных») значений у нормы пыли в коде нет — и в справке
      // их быть не должно (#122, пункт A3).
      expect(text, isNot(contains('Типичные значения')));
    });

    test('шаблон (ноль записей) импортируется обратно без ошибок', () async {
      final store = makeStore(tempDir());
      await store.load();
      final preview = parseDustExcel(exportDustExcel(const []), store);
      expect(preview.errors, isEmpty);
      expect(preview.totalRows, 0);
      expect(preview.items, isEmpty);
    });
  });

  group('сторонние писатели (#65) — общая обвязка xlsx_io', () {
    test('абсолютные Target в rels и пустые inline-строки: '
        'импортируется, данные совпадают', () async {
      final store = makeStore(tempDir());
      await store.load();
      final bytes = File('test/fixtures/dust_import_third_party.xlsx')
          .readAsBytesSync();
      final preview = parseDustExcel(bytes, store);

      expect(preview.totalRows, 3);
      expect(preview.items, hasLength(2));
      final first = preview.items[0];
      expect(first.name, 'Пыль от openpyxl');
      expect(first.character, 'Мелкодисперсная, сухая');
      expect(first.vNorm, 0.55);
      expect(first.note, isNull); // пустая inline-ячейка = пусто
      final second = preview.items[1];
      expect(second.name, 'Пыль без характера');
      expect(second.character, '—'); // пустой характер → прочерк
      expect(second.vNorm, 1.2); // «1,2» с запятой
      expect(second.note, isNull);
      // Битая строка файла названа, остальные прочитаны.
      expect(preview.errors.single.row, 4);
      expect(preview.errors.single.reason, contains('вне диапазона'));
    });

    test('нормализация идемпотентна: файл нашего экспорта не меняется',
        () async {
      final store = makeStore(tempDir());
      await store.load();
      final bytes = exportDustExcel(store.allItems);
      expect(normalizeXlsx(bytes), bytes);
      expect(parseDustExcel(bytes, store).errors, isEmpty);
    });
  });
}
