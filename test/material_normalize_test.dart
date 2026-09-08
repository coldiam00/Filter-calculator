// #124, часть 2: правило ЗАПИСИ пустых справочных строк сведено в одно
// место — FilterMaterial.normalize (lib/data/material.dart, рядом с isBlank).
// Зовётся из двух точек записи: импортёр Excel и ручное заведение.
//
// Конструктор намеренно НЕ нормализует (вариант А из ревью): fromJson идёт
// через конструктор, поэтому нормализация на чтении меняла бы сериализацию
// прочитанных записей ('' → '—'), а с ней — миграцию примеров #116: запись,
// отличавшаяся от заводского эталона только пустой строкой в справочном
// поле, получила бы метку примера и была бы заменена при следующем
// обновлении. Это закреплено тестом ниже (миграция #116).
//
// Парно к PR #141 (#124, часть 1 — UI). Поведение не меняется:
// существующие тесты зелёные без правок (З1), чтение побайтно верно.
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
    test('пустой ввод («», пробелы) и «—» → «—»', () {
      expect(FilterMaterial.normalize(''), '—');
      expect(FilterMaterial.normalize('   '), '—');
      expect(FilterMaterial.normalize('—'), '—');
    });

    test('непустое → без краевых пробелов, без подмены на прочерк', () {
      expect(FilterMaterial.normalize('G4'), 'G4');
      expect(FilterMaterial.normalize('  Синтетика  '), 'Синтетика');
    });
  });

  group('чтение не нормализуется (конструктор/fromJson)', () {
    test('прочитанные «» и «  » остаются как есть; умолчание — «—»', () {
      // fromJson воспроизводит файл как есть — без trim и без подмены на «—».
      final m = FilterMaterial.fromJson({
        'name': 'Тест',
        'group': '—',
        'density': 200,
        't': 0.5,
        'perm': 150,
        'minParticle': '',
        'efficiency': '  ',
        'cleanClass': '',
        'process': '',
      });
      expect(m.cleanClass, '');
      expect(m.minParticle, '');
      expect(m.efficiency, '  ');

      // Умолчание конструктора (поле опущено) — «—», как раньше.
      final def =
          FilterMaterial(name: 'n', group: 'g', density: 1, t: 1, perm: 1);
      expect(def.cleanClass, '—');
      expect(def.minParticle, '—');
      expect(def.efficiency, '—');
    });

    test('миграция #116: запись с «» в cleanClass НЕ получает метку примера',
        () async {
      // Заводской слой: «Тест» с cleanClass «—» и «Эталон» с «G4».
      const factoryJson = '{"version":1,"items":['
          '{"name":"Тест","group":"—","density":200,"t":0.5,"perm":150,'
          '"minParticle":"—","efficiency":"—","cleanClass":"—","process":""},'
          '{"name":"Эталон","group":"Синтетика","density":210,"t":0.6,'
          '"perm":160,"minParticle":"—","efficiency":"—","cleanClass":"G4",'
          '"process":""}]}';
      // Рабочий файл старого формата (без ключа 'examples'): «Тест»
      // отличается от эталона ТОЛЬКО пустой строкой cleanClass («» vs «—»),
      // «Эталон» совпадает с заводским побайтно.
      const workingJson = '{"baseVersion":1,"items":['
          '{"name":"Тест","group":"—","density":200,"t":0.5,"perm":150,'
          '"minParticle":"—","efficiency":"—","cleanClass":"","process":""},'
          '{"name":"Эталон","group":"Синтетика","density":210,"t":0.6,'
          '"perm":160,"minParticle":"—","efficiency":"—","cleanClass":"G4",'
          '"process":""}],"hidden":[]}';

      final dir = Directory.systemTemp.createTempSync('migr124_');
      final workingFile = File('${dir.path}/materials.json');
      workingFile.writeAsStringSync(workingJson);

      final store = CatalogStore<FilterMaterial>(
        factoryLoader: () async => factoryJson,
        workingFileLoader: () async => workingFile,
        fromJson: FilterMaterial.fromJson,
        toJson: (m) => m.toJson(),
        nameOf: (m) => m.name,
      );
      await store.load();

      // Прочитанная пустая строка воспроизведена как есть — не «—».
      expect(store.find('Тест')!.cleanClass, '');
      // Метку примера «Тест» НЕ получает: это правка пользователя, и она
      // не должна быть заменена при следующем обновлении справочника.
      expect(store.isExample('Тест'), isFalse);
      // Положительный контроль: побайтно совпавшая запись — пример.
      expect(store.isExample('Эталон'), isTrue);
    });
  });

  group('одно пустое значение — один результат из обеих точек записи', () {
    test('Excel-импорт: пустые ячейки group/классов → «—»', () async {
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

      expect(m.group, '—');
      expect(m.minParticle, '—');
      expect(m.efficiency, '—');
      expect(m.cleanClass, '—');
      // process не дашируется — это намеренно (подзаголовок списка, #124 ч.1).
      expect(m.process, '');
    });

    testWidgets('ручное заведение: пустые поля → «—», как и Excel-импорт',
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
