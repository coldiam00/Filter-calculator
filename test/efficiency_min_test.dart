// #160, часть A: числовое поле «эффективность_мин» (efficiencyMin, %,
// нижняя граница) рядом с текстовой «Эффективностью». Необязательное:
// null — не указано. В снимок и расчёт не входит.
//
// Excel: колонка «Эффективность мин., %» ищется по заголовку после
// обязательных. Колонки нет — у записи справочника значение сохраняется,
// у новой — пусто; колонка есть и ячейка пуста — значение стёрто.
import 'dart:convert';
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
  const effHeader = kMaterialExcelEfficiencyMinHeader;

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('effmin_'));
  tearDown(() => dir.deleteSync(recursive: true));

  /// Справочник без заводских записей: только пользовательские.
  CatalogStore<FilterMaterial> emptyStore() => CatalogStore<FilterMaterial>(
        factoryLoader: () async => '{"version":1,"items":[]}',
        workingFileLoader: () async => File('${dir.path}/materials.json'),
        fromJson: FilterMaterial.fromJson,
        toJson: (m) => m.toJson(),
        nameOf: (m) => m.name,
        factoryItemsKey: 'items',
      );

  FilterMaterial material(String name, {double? efficiencyMin}) =>
      FilterMaterial(
        name: name,
        group: 'Своя',
        density: 200,
        t: 0.5,
        perm: 150,
        efficiency: '≥ 99,5',
        efficiencyMin: efficiencyMin,
      );

  /// Файл Excel: обязательные колонки, затем [extraHeaders]; строки —
  /// 13 обязательных ячеек + [extra] для каждой.
  List<int> buildExcel(List<String> extraHeaders,
      List<({String name, String efficiency, List<CellValue?> extra})> rows) {
    final excel = Excel.createExcel();
    final sheet = excel[kMaterialExcelSheet];
    excel.delete('Sheet1');
    sheet.appendRow([
      for (final h in kMaterialExcelHeaders) TextCellValue(h),
      for (final h in extraHeaders) TextCellValue(h),
    ]);
    for (final r in rows) {
      sheet.appendRow([
        TextCellValue(r.name),
        TextCellValue('Своя'),
        TextCellValue('200'),
        TextCellValue('0,5'),
        TextCellValue('150'),
        null,
        TextCellValue('—'),
        TextCellValue(r.efficiency),
        TextCellValue('—'),
        TextCellValue('—'),
        TextCellValue(''),
        null,
        null,
        ...r.extra,
      ]);
    }
    return excel.encode()!;
  }

  group('модель и JSON', () {
    test('круг JSON со значением', () {
      final m = material('Со значением', efficiencyMin: 99.5);
      final json = m.toJson();
      expect(json['efficiencyMin'], 99.5);
      final back = FilterMaterial.fromJson(
          jsonDecode(jsonEncode(json)) as Map<String, dynamic>);
      expect(back.efficiencyMin, 99.5);
      expect(back.efficiency, '≥ 99,5');
    });

    test('без значения ключа нет, чтение без ключа — null', () {
      final m = material('Без значения');
      expect(m.toJson().containsKey('efficiencyMin'), isFalse);
      expect(FilterMaterial.fromJson(m.toJson()).efficiencyMin, isNull);
    });

    test('в снимок для расчёта не входит', () {
      final a = material('Снимок', efficiencyMin: 99.5).snapshot();
      final b = material('Снимок').snapshot();
      expect(a, b);
      expect(a.toJson().containsKey('efficiencyMin'), isFalse);
    });

    test('заводской справочник: efficiencyMin по таблице #160 (часть B)',
        () async {
      final store = CatalogStore<FilterMaterial>(
        factoryLoader: () async => File(factoryAssetPath).readAsStringSync(),
        workingFileLoader: () async => File('${dir.path}/materials.json'),
        fromJson: FilterMaterial.fromJson,
        toJson: (m) => m.toJson(),
        nameOf: (m) => m.name,
      );
      await store.load();
      expect(store.items, hasLength(18));
      // Решение координатора (#160, 30.09.2026): числа «Эффективности»
      // — минимум; у Арамида и PPS — из «≥ 99,5»; у «Ручного ввода» пусто.
      const expected = <String, double?>{
        'М704': 13, 'М706': 18, 'М701': 15, 'М711': 99.5, 'М709': 17,
        'М707': 99.6, 'М717': 42.6, 'М718': 42.6, 'PTFE': 99.72,
        'Super Material GF0913': 78.8, 'М710': 7.3, 'М712': 17.8,
        'М721': 21.9, 'М714-1': 66, 'М713': 52.7, 'Арамид': 99.5,
        'PPS': 99.5, 'Ручной ввод': null,
      };
      expect({for (final m in store.items) m.name: m.efficiencyMin},
          expected);
    });
  });

  group('validateMaterial', () {
    List<String> errors(double? v) => validateMaterial(
          material('Проверка', efficiencyMin: v),
          nameTaken: (_) => false,
        ).errors;

    test('-0.1, 100.1, NaN, бесконечность — ошибка', () {
      expect(
          errors(-0.1), contains('Эффективность мин. вне диапазона 0–100 %'));
      expect(
          errors(100.1), contains('Эффективность мин. вне диапазона 0–100 %'));
      expect(
          errors(double.nan),
          contains(
              'Эффективность мин.: нечисловое значение (NaN/бесконечность)'));
      expect(
          errors(double.infinity),
          contains(
              'Эффективность мин.: нечисловое значение (NaN/бесконечность)'));
    });

    test('0, 100 и пусто — допустимо', () {
      expect(errors(0), isEmpty);
      expect(errors(100), isEmpty);
      expect(errors(null), isEmpty);
    });
  });

  group('Excel', () {
    test('круг export → parse → apply сохраняет значение', () async {
      final source = emptyStore();
      await source.load();
      await source.add(material('Своё', efficiencyMin: 99.5));
      await source.add(material('Без значения'));
      final bytes = exportMaterialsExcel(source.allItems);

      File('${dir.path}/materials.json').deleteSync();
      final target = emptyStore();
      await target.load();
      expect(target.items, isEmpty);
      final preview = parseMaterialsExcel(bytes, target);
      expect(preview.errors, isEmpty);
      await applyMaterialsExcelImport(
          target, preview, MaterialImportMode.merge);
      expect(target.find('Своё')!.efficiencyMin, 99.5);
      expect(target.find('Без значения')!.efficiencyMin, isNull);
    });

    test(
        'файла без колонки: у записи справочника значение сохранено, '
        'у новой — пусто, текст «Эффективности» не разбирается', () async {
      final store = emptyStore();
      await store.load();
      await store.add(material('Своё', efficiencyMin: 99.5));
      // Прежний формат: 13 обязательных колонок, без новой.
      final bytes = buildExcel(const [], [
        (name: 'Своё', efficiency: '≥ 99,5', extra: const []),
        (name: 'Новое', efficiency: '99.9', extra: const []),
      ]);
      final preview = parseMaterialsExcel(bytes, store);
      expect(preview.errors, isEmpty);
      await applyMaterialsExcelImport(store, preview, MaterialImportMode.merge);
      expect(store.find('Своё')!.efficiencyMin, 99.5);
      expect(store.find('Новое')!.efficiencyMin, isNull);
      expect(store.find('Новое')!.efficiency, '99.9');
    });

    test('колонка есть, ячейка пуста — значение стёрто', () async {
      final store = emptyStore();
      await store.load();
      await store.add(material('Своё', efficiencyMin: 99.5));
      final bytes = buildExcel(const [
        effHeader
      ], [
        (name: 'Своё', efficiency: '≥ 99,5', extra: [null]),
      ]);
      final preview = parseMaterialsExcel(bytes, store);
      expect(preview.errors, isEmpty);
      await applyMaterialsExcelImport(store, preview, MaterialImportMode.merge);
      expect(store.find('Своё')!.efficiencyMin, isNull);
    });

    test('колонка перед колонками меток читается по заголовку', () async {
      final store = emptyStore();
      await store.load();
      final bytes = buildExcel([
        effHeader,
        kMaterialExcelProvenanceHeaders['density']!,
      ], [
        (
          name: 'Новое',
          efficiency: '—',
          extra: [TextCellValue('97,5'), TextCellValue('паспорт')]
        ),
      ]);
      final preview = parseMaterialsExcel(bytes, store);
      expect(preview.errors, isEmpty);
      final m = preview.items.single;
      expect(m.efficiencyMin, 97.5);
      expect(
          m.provenance['density'], const ProvenanceMark(Provenance.passport));
    });

    test('«abc» и «120» — ошибки строк, импорт не применяется (#150)',
        () async {
      final store = emptyStore();
      await store.load();
      await store.add(material('Своё', efficiencyMin: 99.5));
      final bytes = buildExcel(const [
        effHeader
      ], [
        (name: 'Своё', efficiency: '—', extra: [TextCellValue('abc')]),
        (name: 'Другое', efficiency: '—', extra: [TextCellValue('120')]),
      ]);
      final preview = parseMaterialsExcel(bytes, store);
      expect(preview.errors.map((e) => e.row), [2, 3]);
      expect(preview.errors.first.reason, 'Эффективность мин.: не число «abc»');
      expect(preview.errors.last.reason,
          'Эффективность мин. вне диапазона 0–100 %');
      await expectLater(
          applyMaterialsExcelImport(store, preview, MaterialImportMode.merge),
          throwsArgumentError);
      expect(store.find('Своё')!.efficiencyMin, 99.5);
      expect(store.find('Другое'), isNull);
    });
  });

  group('форма материала', () {
    const fieldLabel = 'Эффективность мин., % (0–100, можно пусто)';

    /// Дождаться конца записи, начатой формой (#164): файл не открываем.
    Future<void> waitSaved(
        WidgetTester tester, CatalogStore<FilterMaterial> store) async {
      for (var i = 0; i < 200 && store.isSaving; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      expect(store.isSaving, isFalse);
    }

    Future<CatalogStore<FilterMaterial>> openEdit(
        WidgetTester tester, FilterMaterial m) async {
      tester.view.physicalSize = const Size(800, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final store = emptyStore();
      await tester.runAsync(() async {
        await store.load();
        await store.add(m);
      });
      await tester.pumpWidget(MaterialApp(
          home: MaterialEditScreen(
              catalog: store, existing: store.find(m.name))));
      await tester.pumpAndSettle();
      return store;
    }

    Future<void> save(
        WidgetTester tester, CatalogStore<FilterMaterial> store) async {
      await tester.tap(find.text('Сохранить'));
      await tester.pump();
      await waitSaved(tester, store);
    }

    testWidgets('ввод «99,5» → сохранено 99.5', (tester) async {
      final store = await openEdit(tester, material('Своё'));
      await tester.enterText(
          find.widgetWithText(TextField, fieldLabel), '99,5');
      await save(tester, store);
      expect(store.find('Своё')!.efficiencyMin, 99.5);
      expect(store.find('Своё')!.efficiency, '≥ 99,5');
    });

    testWidgets('очистка поля → null', (tester) async {
      final store =
          await openEdit(tester, material('Своё', efficiencyMin: 99.5));
      final field = find.widgetWithText(TextField, fieldLabel);
      expect(tester.widget<TextField>(field).controller!.text, '99.5');
      await tester.enterText(field, '');
      await save(tester, store);
      expect(store.find('Своё')!.efficiencyMin, isNull);
    });
  });
}
