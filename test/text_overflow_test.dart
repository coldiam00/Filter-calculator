import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/dust.dart';
import 'package:filter_calculator/data/material.dart' as mat;
import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/dust_screen.dart';
import 'package:filter_calculator/ui/materials_screen.dart';
import 'package:filter_calculator/ui/results_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Регрессионные тесты переполнений (#56): места, где на малом экране
/// (360px) и крупном системном шрифте (1.3) текст налезал/вылезал за край.
/// RenderFlex overflow в widget-тесте валит тест сам — отдельных
/// проверок не нужно.
void main() {
  // Худшая точка матрицы #56: узкий телефон + крупный шрифт.
  const size = Size(360, 640);
  const scale = 1.3;

  Future<void> pumpAt(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MediaQuery(
      data: MediaQueryData(textScaler: const TextScaler.linear(scale)),
      child: MaterialApp(home: screen),
    ));
    await tester.pumpAndSettle();
  }

  CatalogStore<mat.FilterMaterial> matStore(Directory dir) =>
      CatalogStore<mat.FilterMaterial>(
        factoryLoader: () async =>
            File('assets/materials_factory.json').readAsStringSync(),
        workingFileLoader: () async => File('${dir.path}/m.json'),
        fromJson: mat.FilterMaterial.fromJson,
        toJson: (m) => m.toJson(),
        nameOf: (m) => m.name,
        factoryItemsKey: 'items',
      );

  CatalogStore<DustType> dustStore(Directory dir) => CatalogStore<DustType>(
        factoryLoader: () async =>
            File('assets/dust_factory.json').readAsStringSync(),
        workingFileLoader: () async => File('${dir.path}/d.json'),
        fromJson: DustType.fromJson,
        toJson: (d) => d.toJson(),
        nameOf: (d) => d.name,
        factoryItemsKey: 'items',
      );

  testWidgets('результаты: шапка скорости и чипы статусов не вылезают',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpAt(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: ResultsView(
              result: const CalcResult(
                filtrationSpeed: 1.234,
                velocityAllowed: 1.0,
                velocityStatus: CheckStatus.warning,
                pressureStatus: CheckStatus.notApplicable,
                pressureDropMedia: 123.4,
                pressureDropConstruction: 456.7,
                pressureDropTotal: 580.1,
                pleatStatus: PleatStatus.warning,
                warnings: [
                  'Складки сомкнуты у сердцевины: шаг меньше допустимого',
                ],
              ),
              isCone: false,
              mode: CalcMode.byBeta,
              dpAllowed: 150,
            ),
          ),
        ));
    // Подписи статусов видны целиком (перенос, не обрезка).
    expect(find.textContaining('Скорость: внимание'), findsWidgets);
    expect(
        find.textContaining('Сопротивление: выше допуска'), findsWidgets);
  });

  testWidgets('материалы: длинная группа в фильтре сокращается, не ломая '
      'строку поиска', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('ovf56_');
    final store = matStore(dir);
    await tester.runAsync(() async {
      await store.load();
      await store.add(mat.FilterMaterial(
        name: 'Стеклоткань с мембраной ePTFE усиленная',
        group: 'Стекловолокно с покрытием политетрафторэтиленом',
        density: 750,
        t: 0.75,
        perm: 45,
      ));
    });
    await pumpAt(tester, MaterialsScreen(catalog: store));
    // Выбираем длинную группу — кнопка dropdown остаётся в границах строки.
    await tester.tap(find.byType(DropdownButton<String?>));
    await tester.pumpAndSettle();
    await tester.tap(find
        .text('Стекловолокно с покрытием политетрафторэтиленом')
        .last);
    await tester.pumpAndSettle();
    expect(find.text('Стеклоткань с мембраной ePTFE усиленная'), findsWidgets);
  });

  testWidgets('пыль: длинный характер в фильтре сокращается, не ломая '
      'строку поиска', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('ovf56_');
    final store = dustStore(dir);
    await tester.runAsync(() async {
      await store.load();
      await store.add(DustType(
        name: 'Пыль древесная мелкодисперсная',
        character: 'Абразивная, волокнистая, средней слипаемости',
        vNorm: 1.2,
      ));
    });
    await pumpAt(tester, DustScreen(catalog: store));
    await tester.tap(find.byType(DropdownButton<String?>));
    await tester.pumpAndSettle();
    await tester.tap(
        find.text('Абразивная, волокнистая, средней слипаемости').last);
    await tester.pumpAndSettle();
    expect(find.text('Пыль древесная мелкодисперсная'), findsWidgets);
  });
}
