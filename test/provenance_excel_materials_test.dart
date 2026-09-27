import 'dart:convert';
import 'dart:io';

import 'package:excel/excel.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/data/material_excel.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/share/provisional_warning.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:flutter_test/flutter_test.dart';

/// Метки достоверности материалов переживают круг через Excel (#159).
///
/// Приёмка ходит продакшн-путём экрана справочника:
/// exportMaterialsExcel → parseMaterialsExcel → applyMaterialsExcelImport.
/// Заголовки файлов, которые тест собирает сам, — ЛИТЕРАЛЫ: тест фиксирует
/// формат файла, а не повторяет константы кода.
void main() {
  const factoryAssetPath = 'assets/materials_factory.json';

  /// Заголовки прежнего формата (2.5.x и раньше) — ровно 13, литералом.
  const oldHeaders = [
    'Название',
    'Группа',
    'Плотность полотна, г/м²',
    'Толщина полотна, мм',
    'Воздухопроницаемость при 200 Па, л/(м²·с)',
    'Рабочая температура до, °C',
    'Мин. размер частиц, мкм',
    'Эффективность, %',
    'Класс очистки',
    'Хим. стойкость',
    'Процесс применения',
    'H_max гофры, мм',
    'Примечание',
  ];

  /// Колонки меток нового формата — литералом, по полю kProvenanceFields.
  const markHeaders = {
    'density': 'Достоверность: плотность',
    't': 'Достоверность: толщина',
    'perm': 'Достоверность: проницаемость',
    'tMax': 'Достоверность: рабочая температура',
    'chemResistant': 'Достоверность: хим. стойкость',
    'cleanClass': 'Достоверность: класс очистки',
    'hMax': 'Достоверность: H_max',
  };

  const passport = ProvenanceMark(Provenance.passport);
  const provisional = ProvenanceMark(Provenance.provisional);
  const factoryHMax = ProvenanceMark(Provenance.fieldVerified,
      object: 'Гофровочное оборудование', date: '19.08.2026');

  Directory tempDir() =>
      Directory.systemTemp.createTempSync('provenance_excel_materials_');

  CatalogStore<FilterMaterial> makeStore(Directory dir) =>
      CatalogStore<FilterMaterial>(
        factoryLoader: () async => File(factoryAssetPath).readAsStringSync(),
        workingFileLoader: () async => File('${dir.path}/materials.json'),
        fromJson: FilterMaterial.fromJson,
        toJson: (m) => m.toJson(),
        nameOf: (m) => m.name,
      );

  Future<CatalogStore<FilterMaterial>> loadedStore() async {
    final store = makeStore(tempDir());
    await store.load();
    return store;
  }

  /// Полный цикл экрана: разбор → (без ошибок) → применение.
  Future<MaterialExcelPreview> importFile(CatalogStore<FilterMaterial> store,
      List<int> bytes, MaterialImportMode mode) async {
    final preview = parseMaterialsExcel(bytes, store);
    expect(preview.errors, isEmpty, reason: preview.errors.join('\n'));
    await applyMaterialsExcelImport(store, preview, mode);
    return preview;
  }

  /// Правка одной ячейки выгруженного файла (как человек в Excel):
  /// строка — по имени материала, колонка — по тексту заголовка.
  List<int> editCells(
      List<int> bytes, String name, Map<String, CellValue?> byHeader) {
    final excel = Excel.decodeBytes(bytes);
    final sheet = excel['Материалы'];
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

  /// Файл, собранный вручную: [headers] + строки.
  List<int> buildFile(List<String> headers, List<List<CellValue?>> rows) {
    final excel = Excel.createExcel();
    final sheet = excel['Материалы'];
    excel.delete('Sheet1');
    sheet.appendRow([for (final h in headers) TextCellValue(h)]);
    for (final r in rows) {
      sheet.appendRow(r);
    }
    return excel.encode()!;
  }

  /// 13 ячеек прежнего формата из записи [m] с подменами значений.
  List<CellValue?> oldRow(FilterMaterial m, {double? density, String? note}) =>
      [
        TextCellValue(m.name),
        TextCellValue(m.group),
        DoubleCellValue(density ?? m.density),
        DoubleCellValue(m.t),
        DoubleCellValue(m.perm),
        m.tMax == null ? null : DoubleCellValue(m.tMax!),
        TextCellValue(m.minParticle),
        TextCellValue(m.efficiency),
        TextCellValue(m.cleanClass),
        TextCellValue(
            m.chemResistant == null ? '—' : (m.chemResistant! ? 'Да' : 'Нет')),
        TextCellValue(m.process),
        m.hMax == null ? null : DoubleCellValue(m.hMax!),
        (note ?? m.note) == null ? null : TextCellValue(note ?? m.note!),
      ];

  /// Метки заводского справочника: ровно 126 (18 × 7) — 108 passport
  /// (по 18 на шесть полей) и 18 fieldVerified на hMax с реквизитами.
  void expectFactoryMarks(CatalogStore<FilterMaterial> store) {
    final items = store.allItems;
    expect(items, hasLength(18));
    var total = 0;
    final passportByField = <String, int>{};
    var verifiedHMax = 0;
    for (final m in items) {
      for (final f in kProvenanceFields) {
        final mark = m.provenance[f];
        expect(mark, isNotNull, reason: '${m.name}.$f');
        total++;
        if (f == 'hMax') {
          expect(show(mark), show(factoryHMax), reason: '${m.name}.$f');
          verifiedHMax++;
        } else {
          expect(show(mark), show(passport), reason: '${m.name}.$f');
          passportByField[f] = (passportByField[f] ?? 0) + 1;
        }
      }
      expect(m.provenance.keys.toSet(), kProvenanceFields.toSet(),
          reason: m.name);
    }
    expect(total, 126);
    expect(passportByField, {
      'density': 18,
      't': 18,
      'perm': 18,
      'tMax': 18,
      'chemResistant': 18,
      'cleanClass': 18,
    });
    expect(verifiedHMax, 18);
  }

  group('A. круг заводского справочника', () {
    test('«объединить»: все 126 меток на месте, целиком (тег+объект+дата)',
        () async {
      final store = await loadedStore();
      expectFactoryMarks(store); // исходное состояние — то, что сверяем
      final before = {
        for (final m in store.allItems) m.name: Map.of(m.provenance)
      };

      await importFile(store, exportMaterialsExcel(store.allItems),
          MaterialImportMode.merge);

      expectFactoryMarks(store);
      for (final m in store.allItems) {
        expect(show(m.provenance), show(before[m.name]), reason: m.name);
      }
    });

    test(
        '«заменить» в другой справочник: все 126 меток на месте, '
        'и после перечитывания рабочего файла тоже', () async {
      final source = await loadedStore();
      final bytes = exportMaterialsExcel(source.allItems);

      final dir = tempDir();
      final target = makeStore(dir);
      await target.load();
      await importFile(target, bytes, MaterialImportMode.replace);
      expectFactoryMarks(target);
      for (final a in source.allItems) {
        expect(show(target.find(a.name)!.provenance), show(a.provenance),
            reason: a.name);
      }

      // Метки легли в рабочий файл, а не только в память.
      final reread = makeStore(dir);
      await reread.load();
      expectFactoryMarks(reread);
    });
  });

  group('C. изменённое значение — provisional независимо от колонки', () {
    test(
        'density изменена, в колонке «паспорт» → density provisional, '
        'остальные 6 полей прежние', () async {
      final store = await loadedStore();
      final bytes = editCells(exportMaterialsExcel(store.allItems), 'М704', {
        'Плотность полотна, г/м²': DoubleCellValue(181),
      });
      // Колонка метки в файле действительно говорит «паспорт».
      final sheet = Excel.decodeBytes(bytes)['Материалы'];
      final header =
          sheet.rows.first.map((c) => c?.value?.toString() ?? '').toList();
      final row =
          sheet.rows.firstWhere((r) => r[0]?.value.toString() == 'М704');
      expect(header, contains(markHeaders['density']));
      expect(row[header.indexOf(markHeaders['density']!)]?.value.toString(),
          'паспорт');

      await importFile(store, bytes, MaterialImportMode.merge);

      final m = store.find('М704')!;
      expect(m.density, 181);
      expect(show(m.provenance['density']), show(provisional));
      for (final f in ['t', 'perm', 'tMax', 'chemResistant', 'cleanClass']) {
        expect(show(m.provenance[f]), show(passport), reason: f);
      }
      expect(show(m.provenance['hMax']), show(factoryHMax));
    });

    test(
        'hMax изменён при fieldVerified в колонке → provisional без объекта '
        'и даты', () async {
      final store = await loadedStore();
      final bytes = editCells(exportMaterialsExcel(store.allItems), 'М706', {
        'H_max гофры, мм': DoubleCellValue(65),
      });

      await importFile(store, bytes, MaterialImportMode.merge);

      final m = store.find('М706')!;
      expect(m.hMax, 65);
      expect(show(m.provenance['hMax']), show(provisional));
      expect(m.provenance['hMax']!.object, isNull);
      expect(m.provenance['hMax']!.date, isNull);
      for (final f in [
        'density',
        't',
        'perm',
        'tMax',
        'chemResistant',
        'cleanClass'
      ]) {
        expect(show(m.provenance[f]), show(passport), reason: f);
      }
    });

    test(
        'изменены только поля без меток (примечание, группа, процесс) → '
        'все 7 меток прежние', () async {
      final store = await loadedStore();
      final bytes = editCells(exportMaterialsExcel(store.allItems), 'М701', {
        'Примечание': TextCellValue('новое примечание'),
        'Группа': TextCellValue('Другая группа'),
        'Процесс применения': TextCellValue('Другой процесс'),
      });

      await importFile(store, bytes, MaterialImportMode.merge);

      final m = store.find('М701')!;
      expect(m.note, 'новое примечание');
      for (final f in kProvenanceFields.where((f) => f != 'hMax')) {
        expect(show(m.provenance[f]), show(passport), reason: f);
      }
      expect(show(m.provenance['hMax']), show(factoryHMax));
    });
  });

  group('D. прежний формат нашего экспорта (13 колонок, без меток)', () {
    test(
        'неизменённая — прежние метки, изменённая — provisional по полю, '
        'новая — «не указано»', () async {
      final store = await loadedStore();
      final m704 = store.find('М704')!;
      final m706 = store.find('М706')!;
      final bytes = buildFile(oldHeaders, [
        oldRow(m704),
        oldRow(m706, density: 250),
        oldRow(FilterMaterial(
            name: 'Новый материал',
            group: 'Своя',
            density: 200,
            t: 0.5,
            perm: 150,
            tMax: 90,
            chemResistant: true,
            hMax: 50)),
      ]);

      final preview = await importFile(store, bytes, MaterialImportMode.merge);
      expect(preview.totalRows, 3);

      final a = store.find('М704')!;
      for (final f in kProvenanceFields.where((f) => f != 'hMax')) {
        expect(show(a.provenance[f]), show(passport), reason: 'М704.$f');
      }
      expect(show(a.provenance['hMax']), show(factoryHMax));

      final b = store.find('М706')!;
      expect(b.density, 250);
      expect(show(b.provenance['density']), show(provisional));
      for (final f in ['t', 'perm', 'tMax', 'chemResistant', 'cleanClass']) {
        expect(show(b.provenance[f]), show(passport), reason: 'М706.$f');
      }
      expect(show(b.provenance['hMax']), show(factoryHMax));

      expect(show(store.find('Новый материал')!.provenance), isEmpty);
    });
  });

  group('E. сторонний файл без колонок меток', () {
    CalcResult calc(MaterialSnapshot m) =>
        FilterCalculator.calculate(kModes[0].buildInputs(const {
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
          'gasTemperature': 60,
        },
            driving: 'targetArea',
            material: m,
            workMode: WorkMode.pulse,
            aggressive: true,
            velocityCeiling: 1.2));

    for (final (fixture, newNames) in [
      ('materials_import_abs_target.xlsx', ['Новый материал Y']),
      ('materials_import_empty_inline.xlsx', ['М705', 'Новый материал Z']),
    ]) {
      test(
          '$fixture: не падает, у новых записей карта меток пустая, '
          'предупреждение #89 молчит', () async {
        final store = await loadedStore();
        for (final n in newNames) {
          expect(store.find(n), isNull, reason: '$n — новая запись');
        }
        final bytes = File('test/fixtures/$fixture').readAsBytesSync();

        await importFile(store, bytes, MaterialImportMode.merge);

        for (final n in newNames) {
          final m = store.find(n)!;
          expect(show(m.provenance), isEmpty, reason: n);
          expect(
              provisionalInputs(
                  result: calc(m.snapshot()),
                  material: m.snapshot(),
                  aggressive: true),
              isEmpty,
              reason: n);
        }
      });
    }

    test(
        'materials_import_abs_target.xlsx: изменённая perm у заводской М704 '
        '→ provisional, неизменённая density — прежний паспорт', () async {
      final store = await loadedStore();
      final bytes = File('test/fixtures/materials_import_abs_target.xlsx')
          .readAsBytesSync();
      await importFile(store, bytes, MaterialImportMode.merge);
      final m = store.find('М704')!;
      expect(m.perm, 999);
      expect(show(m.provenance['perm']), show(provisional));
      expect(show(m.provenance['density']), show(passport));
    });
  });

  group('F. грамматика меток — круг точный', () {
    const variants = <ProvenanceMark>[
      ProvenanceMark(Provenance.passport),
      ProvenanceMark(Provenance.measured),
      ProvenanceMark(Provenance.provisional),
      ProvenanceMark(Provenance.fieldVerified),
      ProvenanceMark(Provenance.fieldVerified, object: 'Цех №3'),
      ProvenanceMark(Provenance.fieldVerified, date: '01.02.2027'),
      ProvenanceMark(Provenance.fieldVerified,
          object: 'Гофровочное оборудование', date: '19.08.2026'),
      // Объект с разделителями грамматики: кавычки-ёлочки (в т.ч. двойная
      // закрывающая), запятая, двоеточие, «дата:» внутри текста.
      ProvenanceMark(Provenance.fieldVerified,
          object: 'Цех «Север»», корпус 2, дата: «вчера»', date: '19.08.2026'),
      ProvenanceMark(Provenance.fieldVerified,
          object: '»', date: 'дата: «x», объект: «y»'),
      // Пустые и пробельные реквизиты — не то же, что их отсутствие.
      ProvenanceMark(Provenance.fieldVerified, object: '', date: ''),
      ProvenanceMark(Provenance.fieldVerified, object: '  с пробелами  '),
    ];

    /// Записи, в которых каждая метка из [variants] стоит на каждом поле.
    List<FilterMaterial> carriers() => [
          for (var i = 0; i < variants.length; i++)
            FilterMaterial(
              name: 'Носитель $i',
              group: 'Тест',
              density: 200,
              t: 0.5,
              perm: 150,
              tMax: 90,
              cleanClass: 'F7',
              chemResistant: false,
              hMax: 50,
              provenance: {
                for (var k = 0; k < kProvenanceFields.length; k++)
                  kProvenanceFields[k]: variants[(i + k) % variants.length],
              },
            ),
        ];

    test('в пустой справочник («заменить»): каждая метка — ровно та же',
        () async {
      final source = carriers();
      final store = await loadedStore();
      await importFile(
          store, exportMaterialsExcel(source), MaterialImportMode.replace);
      for (final a in source) {
        expect(show(store.find(a.name)!.provenance), show(a.provenance),
            reason: a.name);
      }
    });

    test('в справочник с теми же записями («объединить»): то же', () async {
      final store = await loadedStore();
      for (final m in carriers()) {
        await store.add(m);
      }
      await importFile(
          store, exportMaterialsExcel(carriers()), MaterialImportMode.merge);
      for (final a in carriers()) {
        expect(show(store.find(a.name)!.provenance), show(a.provenance),
            reason: a.name);
      }
    });

    test('текст ячейки — слова экрана; пробелы по краям и регистр прощаются',
        () async {
      final base = FilterMaterial(
          name: 'Ручной', group: 'Тест', density: 200, t: 0.5, perm: 150);
      final store = await loadedStore();
      final bytes = buildFile([
        ...oldHeaders,
        ...markHeaders.values
      ], [
        [
          ...oldRow(base),
          TextCellValue('  ПАСПОРТ '),
          TextCellValue('Измерено'),
          TextCellValue('предварительное значение'),
          TextCellValue('Проверено на объекте'),
          TextCellValue('проверено на объекте, объект: «Цех»'),
          TextCellValue('проверено на объекте, дата: «19.08.2026»'),
          TextCellValue(
              'Проверено на объекте, объект: «Цех ««А»»», дата: «19.08.2026»'),
        ],
      ]);
      await importFile(store, bytes, MaterialImportMode.merge);
      expect(
          show(store.find('Ручной')!.provenance),
          show({
            'density': passport,
            't': const ProvenanceMark(Provenance.measured),
            'perm': provisional,
            'tMax': const ProvenanceMark(Provenance.fieldVerified),
            'chemResistant':
                const ProvenanceMark(Provenance.fieldVerified, object: 'Цех'),
            'cleanClass': const ProvenanceMark(Provenance.fieldVerified,
                date: '19.08.2026'),
            'hMax': const ProvenanceMark(Provenance.fieldVerified,
                object: 'Цех «А»', date: '19.08.2026'),
          }));
    });
  });

  group('G. незнакомый текст в колонке', () {
    test(
        'ошибка строки со списком допустимых, импорт не применяется, '
        'справочник не изменился', () async {
      final store = await loadedStore();
      final before = jsonEncode([for (final m in store.allItems) m.toJson()]);
      final m704 = store.find('М704')!;
      final bytes = buildFile([
        ...oldHeaders,
        markHeaders['density']!
      ], [
        [...oldRow(m704, note: 'правка'), TextCellValue('паспортт')],
        oldRow(FilterMaterial(
            name: 'Хороший', group: 'Тест', density: 200, t: 0.5, perm: 150)),
      ]);

      final preview = parseMaterialsExcel(bytes, store);
      expect(preview.errors, hasLength(1));
      final e = preview.errors.single;
      expect(e.row, 2);
      expect(e.reason, contains('паспортт'));
      for (final allowed in [
        'паспорт',
        'измерено',
        'предварительное значение',
        'проверено на объекте',
      ]) {
        expect(e.reason, contains(allowed));
      }

      for (final mode in MaterialImportMode.values) {
        await expectLater(applyMaterialsExcelImport(store, preview, mode),
            throwsA(isA<ArgumentError>()));
      }
      expect(jsonEncode([for (final m in store.allItems) m.toJson()]), before);
    });
  });

  group('H. новая запись с «паспорт» в колонке', () {
    test('→ passport; пустые колонки той же строки → «не указано»', () async {
      final store = await loadedStore();
      final bytes = buildFile([
        ...oldHeaders,
        ...markHeaders.values
      ], [
        [
          ...oldRow(FilterMaterial(
              name: 'Свой паспортный',
              group: 'Тест',
              density: 200,
              t: 0.5,
              perm: 150)),
          TextCellValue('паспорт'),
        ],
      ]);
      await importFile(store, bytes, MaterialImportMode.merge);
      expect(show(store.find('Свой паспортный')!.provenance),
          show({'density': passport}));
    });
  });

  group('ловушки сравнения значений', () {
    test(
        'число, пересохранённое Excel с хвостом (0.46000000000000002), — '
        'то же значение, метка прежняя', () async {
      final store = await loadedStore();
      final m704 = store.find('М704')!;
      final cells = oldRow(m704);
      expect(m704.t, 0.46);
      expect(double.parse('0.46000000000000002'), 0.46);
      cells[3] = TextCellValue('0.46000000000000002');
      await importFile(
          store, buildFile(oldHeaders, [cells]), MaterialImportMode.merge);
      expect(show(store.find('М704')!.provenance['t']), show(passport));
    });

    test(
        "cleanClass '' в справочнике и '—' из файла — то же значение; "
        'null-поля (tMax, hMax, хим. стойкость) — тоже', () async {
      FilterMaterial own(String name) => FilterMaterial(
            name: name,
            group: 'Тест',
            density: 200,
            t: 0.5,
            perm: 150,
            cleanClass: '', // конструктор не нормализует
            provenance: {for (final f in kProvenanceFields) f: passport},
          );
      final store = await loadedStore();
      await store.add(own('Без колонок'));
      await store.add(own('С колонками'));
      expect(store.find('Без колонок')!.cleanClass, '');

      // Прежний формат: колонок меток нет — действует только «то же значение».
      await importFile(
          store,
          buildFile(oldHeaders, [oldRow(own('Без колонок'))]),
          MaterialImportMode.merge);
      // Новый формат: в колонках «паспорт», значения те же.
      await importFile(store, exportMaterialsExcel([own('С колонками')]),
          MaterialImportMode.merge);

      for (final name in ['Без колонок', 'С колонками']) {
        final m = store.find(name)!;
        expect(m.cleanClass, '—', reason: name);
        expect(m.tMax, isNull);
        expect(m.hMax, isNull);
        expect(m.chemResistant, isNull);
        expect(show(m.provenance),
            show({for (final f in kProvenanceFields) f: passport}),
            reason: name);
      }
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
