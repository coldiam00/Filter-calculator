import 'dart:convert';
import 'dart:io';

import 'package:excel/excel.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/dust.dart';
import 'package:filter_calculator/data/dust_excel.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/share/provisional_warning.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:flutter_test/flutter_test.dart';

/// Метка достоверности нормы пыли переживает круг через Excel (#159).
///
/// Приёмка ходит продакшн-путём экрана справочника пыли:
/// exportDustExcel → parseDustExcel → applyDustExcelImport. Метка у пыли
/// одна на запись, сравнивается только vNorm. Заголовки файлов, которые
/// тест собирает сам, — ЛИТЕРАЛЫ.
void main() {
  const factoryAssetPath = 'assets/dust_factory.json';

  /// Заголовки прежнего формата — ровно 4, литералом.
  const oldHeaders = [
    'Процесс / пыль',
    'Характер пыли',
    'Норма скорости v_норма, м/мин',
    'Примечание',
  ];

  /// Колонка метки нового формата — литералом.
  const markHeader = 'Достоверность: v_норма';

  const passport = ProvenanceMark(Provenance.passport);
  const provisional = ProvenanceMark(Provenance.provisional);

  /// Записи с документированным источником (dust_catalog_test).
  const documented = {
    'Ручная сварка',
    'Роботизированная сварка, непрерывно',
    'Лазер / плазма / газовая резка',
  };

  Directory tempDir() =>
      Directory.systemTemp.createTempSync('provenance_excel_dust_');

  CatalogStore<DustType> makeStore(Directory dir) => CatalogStore<DustType>(
        factoryLoader: () async => File(factoryAssetPath).readAsStringSync(),
        workingFileLoader: () async => File('${dir.path}/dust.json'),
        fromJson: DustType.fromJson,
        toJson: (d) => d.toJson(),
        nameOf: (d) => d.name,
      );

  Future<CatalogStore<DustType>> loadedStore() async {
    final store = makeStore(tempDir());
    await store.load();
    return store;
  }

  Future<void> importFile(CatalogStore<DustType> store, List<int> bytes,
      DustImportMode mode) async {
    final preview = parseDustExcel(bytes, store);
    expect(preview.errors, isEmpty, reason: preview.errors.join('\n'));
    await applyDustExcelImport(store, preview, mode);
  }

  /// Правка ячеек выгруженного файла: строка — по имени, колонка — по
  /// тексту заголовка.
  List<int> editCells(
      List<int> bytes, String name, Map<String, CellValue?> byHeader) {
    final excel = Excel.decodeBytes(bytes);
    final sheet = excel['Пыль'];
    final header =
        sheet.rows.first.map((c) => c?.value?.toString() ?? '').toList();
    final r = sheet.rows.indexWhere(
        (row) => row.isNotEmpty && row[0]?.value.toString() == name);
    expect(r, greaterThan(0), reason: name);
    for (final e in byHeader.entries) {
      final c = header.indexOf(e.key);
      expect(c, greaterThanOrEqualTo(0), reason: e.key);
      sheet.updateCell(
          CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r), e.value);
    }
    return excel.encode()!;
  }

  List<int> buildFile(List<String> headers, List<List<CellValue?>> rows) {
    final excel = Excel.createExcel();
    final sheet = excel['Пыль'];
    excel.delete('Sheet1');
    sheet.appendRow([for (final h in headers) TextCellValue(h)]);
    for (final r in rows) {
      sheet.appendRow(r);
    }
    return excel.encode()!;
  }

  List<CellValue?> oldRow(DustType d, {double? vNorm, String? note}) => [
        TextCellValue(d.name),
        TextCellValue(d.character),
        DoubleCellValue(vNorm ?? d.vNorm),
        (note ?? d.note) == null ? null : TextCellValue(note ?? d.note!),
      ];

  /// Заводские метки: 13 записей — 3 passport + 10 provisional.
  void expectFactoryMarks(CatalogStore<DustType> store) {
    final items = store.allItems;
    expect(items, hasLength(13));
    var p = 0, v = 0;
    for (final d in items) {
      if (documented.contains(d.name)) {
        expect(show(d.provenance), show(passport), reason: d.name);
        p++;
      } else {
        expect(show(d.provenance), show(provisional), reason: d.name);
        v++;
      }
    }
    expect((p, v), (3, 10));
  }

  group('B. круг заводской пыли', () {
    test('«объединить»: 13 меток на месте (3 passport + 10 provisional)',
        () async {
      final store = await loadedStore();
      expectFactoryMarks(store);
      await importFile(
          store, exportDustExcel(store.allItems), DustImportMode.merge);
      expectFactoryMarks(store);
    });

    test(
        '«заменить» в другой справочник: 13 меток на месте, и после '
        'перечитывания рабочего файла тоже', () async {
      final source = await loadedStore();
      final dir = tempDir();
      final target = makeStore(dir);
      await target.load();
      await importFile(
          target, exportDustExcel(source.allItems), DustImportMode.replace);
      expectFactoryMarks(target);

      final reread = makeStore(dir);
      await reread.load();
      expectFactoryMarks(reread);
    });
  });

  group('C. изменённая норма — provisional независимо от колонки', () {
    test(
        'vNorm изменена у паспортной записи, в колонке «паспорт» → '
        'provisional; неизменённая паспортная в том же файле — passport',
        () async {
      final store = await loadedStore();
      final bytes = editCells(exportDustExcel(store.allItems), 'Ручная сварка',
          {'Норма скорости v_норма, м/мин': DoubleCellValue(0.45)});
      final sheet = Excel.decodeBytes(bytes)['Пыль'];
      final header =
          sheet.rows.first.map((c) => c?.value?.toString() ?? '').toList();
      final row = sheet.rows
          .firstWhere((r) => r[0]?.value.toString() == 'Ручная сварка');
      expect(header, contains(markHeader));
      expect(row[header.indexOf(markHeader)]?.value.toString(), 'паспорт');

      await importFile(store, bytes, DustImportMode.merge);

      expect(store.find('Ручная сварка')!.vNorm, 0.45);
      expect(show(store.find('Ручная сварка')!.provenance), show(provisional));
      expect(show(store.find('Лазер / плазма / газовая резка')!.provenance),
          show(passport));
    });

    test('изменены только характер и примечание → метка прежняя', () async {
      final store = await loadedStore();
      final bytes = editCells(exportDustExcel(store.allItems),
          'Роботизированная сварка, непрерывно', {
        'Характер пыли': TextCellValue('Другой характер'),
        'Примечание': TextCellValue('Другое примечание'),
      });
      await importFile(store, bytes, DustImportMode.merge);
      final d = store.find('Роботизированная сварка, непрерывно')!;
      expect(d.character, 'Другой характер');
      expect(d.note, 'Другое примечание');
      expect(show(d.provenance), show(passport));
    });
  });

  group('D. прежний формат нашего экспорта (4 колонки, без метки)', () {
    test(
        'неизменённая — прежняя метка, изменённая — provisional, '
        'новая — «не указано» (null)', () async {
      final store = await loadedStore();
      final same = store.find('Ручная сварка')!;
      final changed = store.find('Лазер / плазма / газовая резка')!;
      final bytes = buildFile(oldHeaders, [
        oldRow(same),
        oldRow(changed, vNorm: changed.vNorm + 0.1),
        oldRow(DustType(name: 'Новая пыль', character: '—', vNorm: 0.8)),
      ]);
      await importFile(store, bytes, DustImportMode.merge);

      expect(show(store.find('Ручная сварка')!.provenance), show(passport));
      expect(show(store.find('Лазер / плазма / газовая резка')!.provenance),
          show(provisional));
      expect(show(store.find('Новая пыль')!.provenance), isNull);
    });

    test('норма, пересохранённая Excel с хвостом, — то же значение', () async {
      final store = await loadedStore();
      final d = store.find('Ручная сварка')!;
      // Текст ячейки отличается, число — то же самое double.
      final text = d.vNorm.toStringAsPrecision(17);
      expect(text, isNot('${d.vNorm}'));
      expect(double.parse(text), d.vNorm);
      final bytes = buildFile(oldHeaders, [
        [
          TextCellValue(d.name),
          TextCellValue(d.character),
          TextCellValue(text)
        ],
      ]);
      await importFile(store, bytes, DustImportMode.merge);
      expect(show(store.find('Ручная сварка')!.provenance), show(passport));
    });
  });

  group('E. сторонний файл без колонки метки', () {
    test(
        'dust_import_third_party.xlsx: не падает, у новых записей метка '
        'null, предупреждение #89 по норме молчит', () async {
      final store = await loadedStore();
      final bytes =
          File('test/fixtures/dust_import_third_party.xlsx').readAsBytesSync();
      final preview = parseDustExcel(bytes, store);
      expect(preview.items, hasLength(2));
      for (final d in preview.items) {
        expect(store.find(d.name), isNull, reason: '${d.name} — новая');
        expect(show(d.provenance), isNull, reason: d.name);
      }

      // Норма этой пыли реально ограничивает скорость — иначе проверка
      // предупреждения ничего бы не доказала.
      final dust = preview.items.first;
      final r = FilterCalculator.calculate(kModes[0].buildInputs(const {
        'height': 600,
        'dOut': 400,
        'dIn': 260,
        'targetArea': 10,
        'thickness': 0.46,
        'capsHeight': 35,
        'kEff': 1,
        'gap': 2,
        'flow': 600,
        'dpAllowed': 150,
      },
          driving: 'targetArea',
          material: kFactoryM704Snapshot,
          workMode: WorkMode.pulse,
          dustNorm: dust.vNorm,
          velocityCeiling: 1.2));
      expect(r.velocityLimit, VelocityLimit.dustNorm);
      expect(
          provisionalInputs(
              result: r,
              material: kFactoryM704Snapshot,
              dustTypeName: dust.name,
              dustNormProvenance: dust.provenance),
          isEmpty);
    });
  });

  group('F. грамматика метки — круг точный', () {
    const variants = <ProvenanceMark>[
      ProvenanceMark(Provenance.passport),
      ProvenanceMark(Provenance.measured),
      ProvenanceMark(Provenance.provisional),
      ProvenanceMark(Provenance.fieldVerified),
      ProvenanceMark(Provenance.fieldVerified, object: 'Цех №3'),
      ProvenanceMark(Provenance.fieldVerified, date: '01.02.2027'),
      ProvenanceMark(Provenance.fieldVerified,
          object: 'Гофровочное оборудование', date: '19.08.2026'),
      ProvenanceMark(Provenance.fieldVerified,
          object: 'Цех «Север»», корпус 2, дата: «вчера»', date: '19.08.2026'),
      ProvenanceMark(Provenance.fieldVerified, object: '', date: ''),
    ];

    List<DustType> carriers() => [
          for (var i = 0; i < variants.length; i++)
            DustType(
                name: 'Носитель $i',
                character: '—',
                vNorm: 1.0,
                provenance: variants[i]),
        ];

    test(
        'в справочник без этих записей («заменить») и с ними '
        '(«объединить»): каждая метка — ровно та же', () async {
      final source = carriers();

      final fresh = await loadedStore();
      await importFile(fresh, exportDustExcel(source), DustImportMode.replace);
      for (final a in source) {
        expect(show(fresh.find(a.name)!.provenance), show(a.provenance),
            reason: a.name);
      }

      final same = await loadedStore();
      for (final d in carriers()) {
        await same.add(d);
      }
      await importFile(same, exportDustExcel(source), DustImportMode.merge);
      for (final a in source) {
        expect(show(same.find(a.name)!.provenance), show(a.provenance),
            reason: a.name);
      }
    });
  });

  group('G. незнакомый текст в колонке', () {
    test(
        'ошибка строки со списком допустимых, импорт не применяется, '
        'справочник не изменился', () async {
      final store = await loadedStore();
      final before = jsonEncode([for (final d in store.allItems) d.toJson()]);
      final d = store.find('Ручная сварка')!;
      final bytes = buildFile([
        ...oldHeaders,
        markHeader
      ], [
        oldRow(DustType(name: 'Хорошая', character: '—', vNorm: 0.8)),
        [...oldRow(d, note: 'правка'), TextCellValue('паспорт!')],
      ]);

      final preview = parseDustExcel(bytes, store);
      expect(preview.errors, hasLength(1));
      final e = preview.errors.single;
      expect(e.row, 3);
      expect(e.reason, contains('паспорт!'));
      for (final allowed in [
        'паспорт',
        'измерено',
        'предварительное значение',
        'проверено на объекте',
      ]) {
        expect(e.reason, contains(allowed));
      }
      for (final mode in DustImportMode.values) {
        await expectLater(applyDustExcelImport(store, preview, mode),
            throwsA(isA<ArgumentError>()));
      }
      expect(jsonEncode([for (final d in store.allItems) d.toJson()]), before);
    });
  });

  group('H. новая запись с «паспорт» в колонке', () {
    test('→ passport; соседняя новая с пустой колонкой → null', () async {
      final store = await loadedStore();
      final bytes = buildFile([
        ...oldHeaders,
        markHeader
      ], [
        [
          ...oldRow(
              DustType(name: 'Своя паспортная', character: '—', vNorm: 1.1)),
          TextCellValue('паспорт'),
        ],
        oldRow(DustType(name: 'Своя без метки', character: '—', vNorm: 1.1)),
      ]);
      await importFile(store, bytes, DustImportMode.merge);
      expect(show(store.find('Своя паспортная')!.provenance), show(passport));
      expect(show(store.find('Своя без метки')!.provenance), isNull);
    });
  });
}

/// Метка (или карта меток) в сравнимом и читаемом виде: [ProvenanceMark]
/// без toString печатается как «Instance of», а toJson различает тег,
/// объект и дату (в т.ч. пустую строку от отсутствия) — сравнение целиком.
Object? show(Object? m) => switch (m) {
      ProvenanceMark() => m.toJson(),
      Map<String, ProvenanceMark>() => {
          for (final e in m.entries) e.key: e.value.toJson()
        },
      _ => m,
    };
