// #124, часть 2: правило ЗАПИСИ пустых справочных строк сведено в одно
// место — FilterMaterial.normalize (lib/data/material.dart, рядом с isBlank).
// До #124 подстановка «—» жила в трёх копиях: импортёр Excel, ручное
// заведение, умолчания конструктора. Здесь доказывается, что все три
// точки входа на ОДНОМ И ТОМ ЖЕ пустом вводе дают один результат.
//
// Парно к PR-2 (#124, часть 1 — UI): тот меняет экран, этот — только
// запись. Поведение записи не меняется — существующие тесты зелёные
// без правок (З1), экспорт Excel побайтно прежний.
import 'dart:io';

import 'package:excel/excel.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/data/material_excel.dart';
import 'package:filter_calculator/ui/materials_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const factoryAssetPath = 'assets/materials_factory.json';

  CatalogStore<FilterMaterial> makeStore() {
    final dir = Directory.systemTemp.createTempSync('norm124_');
    return CatalogStore<FilterMaterial>(
      factoryLoader: () async => File(factoryAssetPath).readAsStringSync(),
      workingFileLoader: () async => File('${dir.path}/materials.json'),
      fromJson: FilterMaterial.fromJson,
      toJson: (m) => m.toJson(),
      nameOf: (m) => m.name,
    );
  }

  /// Собрать .xlsx из одной строки данных (заголовки — эталон экспорта).
  List<int> buildExcel(List<CellValue?> dataRow) {
    final excel = Excel.createExcel();
    final sheet = excel[kMaterialExcelSheet];
    excel.delete('Sheet1');
    sheet.appendRow([for (final h in kMaterialExcelHeaders) TextCellValue(h)]);
    sheet.appendRow(dataRow);
    return excel.encode()!;
  }

  /// Строка данных: обязательные поля заполнены, справочные — параметрами.
  /// Колонки 0..12 = kMaterialExcelHeaders (название, группа, плотность,
  /// толщина, проницаемость, температура, мин.размер, эффективность,
  /// класс очистки, хим.стойкость, процесс, H_max, примечание).
  List<CellValue?> row({
    String name = 'Тестовый',
    String group = '—',
    String minParticle = '—',
    String efficiency = '—',
    String cleanClass = '—',
    String process = '',
  }) =>
      [
        TextCellValue(name),
        TextCellValue(group),
        TextCellValue('200'),
        TextCellValue('0,5'),
        TextCellValue('150'),
        null, // tMax
        TextCellValue(minParticle),
        TextCellValue(efficiency),
        TextCellValue(cleanClass),
        TextCellValue('—'), // хим.стойкость
        TextCellValue(process),
        null, // hMax
        null, // примечание
      ];

  group('FilterMaterial.normalize — правило записи (#124)', () {
    test('пустой ввод (null, «», пробелы) и «—» → «—»', () {
      expect(FilterMaterial.normalize(null), '—');
      expect(FilterMaterial.normalize(''), '—');
      expect(FilterMaterial.normalize('   '), '—');
      expect(FilterMaterial.normalize('—'), '—');
    });

    test('непустое → без краевых пробелов, без подмены на прочерк', () {
      expect(FilterMaterial.normalize('G4'), 'G4');
      expect(FilterMaterial.normalize('  Синтетика  '), 'Синтетика');
    });
  });

  group('одно пустое значение — один результат из всех трёх точек входа', () {
    test('конструктор: пустые minParticle/efficiency/cleanClass → «—»', () {
      final m = FilterMaterial(
        name: 'n',
        group: 'g',
        density: 1,
        t: 1,
        perm: 1,
        minParticle: '',
        efficiency: '',
        cleanClass: '',
      );
      expect(m.minParticle, '—');
      expect(m.efficiency, '—');
      expect(m.cleanClass, '—');
    });

    test('Excel-импорт: пустые ячейки → «—», как конструктор на том же вводе',
        () async {
      final store = makeStore();
      await store.load();
      final bytes = buildExcel(row(
        name: 'Импорт',
        group: '',
        minParticle: '',
        efficiency: '',
        cleanClass: '',
      ));
      final preview = parseMaterialsExcel(bytes, store);
      expect(preview.errors, isEmpty);
      final m = preview.items.single;

      // Группа и классы очистки — «—», как при ручном заведении.
      expect(m.group, '—');
      expect(m.minParticle, '—');
      expect(m.efficiency, '—');
      expect(m.cleanClass, '—');
      // process не дашируется — это намеренно (подзаголовок списка, #124 ч.1).
      expect(m.process, '');

      // Ровно то же, что даёт конструктор на том же пустом вводе.
      final byCtor = FilterMaterial(
        name: 'Импорт',
        group: '',
        density: 200,
        t: 0.5,
        perm: 150,
      );
      expect(m.minParticle, byCtor.minParticle);
      expect(m.efficiency, byCtor.efficiency);
      expect(m.cleanClass, byCtor.cleanClass);
    });

    testWidgets('ручное заведение: пустые поля → «—», как конструктор и Excel',
        (tester) async {
      // Весь формуляр должен быть построен (кнопка «Сохранить» — внизу
      // ленивого ListView, на дефолтном экране не отстраивается).
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final store = makeStore();
      await tester.runAsync(() => store.load());
      await tester.pumpWidget(
          MaterialApp(home: MaterialEditScreen(catalog: store)));
      await tester.pumpAndSettle();

      // Только имя (обязательное): остальные поля — пустые, как «пустой ввод».
      await tester.enterText(find.byType(TextField).at(0), 'Ручной тест');
      await tester.tap(find.text('Сохранить'));
      await tester.pump();

      final m = store.find('Ручной тест');
      expect(m, isNotNull);
      expect(m!.group, '—');
      expect(m.minParticle, '—');
      expect(m.efficiency, '—');
      expect(m.cleanClass, '—');
      expect(m.process, '');
    });
  });
}
