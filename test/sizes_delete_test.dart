import 'dart:io';

import 'package:filter_calculator/data/cartridge_size.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/mode_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Удаление сохранённого типоразмера (#59): кнопка-корзина, диалог
/// подтверждения, сброс выбора без потери введённых размеров,
/// персистентность удаления.
void main() {
  const factoryAssetPath = 'assets/sizes_factory.json';

  const size = CartridgeSize(
    name: 'ФВ-450',
    shape: FilterShape.cylinder,
    height: 600,
    capsHeight: 35,
    dOut: 400,
    dIn: 260,
  );

  CatalogStore<CartridgeSize> makeStore(Directory dir) =>
      CatalogStore<CartridgeSize>(
        factoryLoader: () async => File(factoryAssetPath).readAsStringSync(),
        workingFileLoader: () async => File('${dir.path}/sizes.json'),
        fromJson: CartridgeSize.fromJson,
        toJson: (s) => s.toJson(),
        nameOf: (s) => s.name,
        factoryItemsKey: 'sizes',
      );

  // --- Персистентность: слой данных, реальная зона (без FakeAsync) ---

  test('персистентность: store.remove пишет рабочий файл, после '
      'перезагрузки записи нет', () async {
    final dir = Directory.systemTemp.createTempSync('sizes_del_');
    final store = makeStore(dir);
    await store.load();
    await store.add(size);
    await store.remove(size.name);
    final store2 = makeStore(dir);
    await store2.load();
    expect(store2.find(size.name), isNull);
  });

  // --- Виджет-тесты UI ---

  late CatalogStore<CartridgeSize> store;

  // Реальный файловый IO — только в setUp (вне FakeAsync-зоны testWidgets).
  setUp(() async {
    // ResultsView внутри ModeScreen читает состояние детализации (#66).
    SharedPreferences.setMockInitialValues({});
    store = makeStore(Directory.systemTemp.createTempSync('sizes_del_'));
    await store.load();
    await store.add(size);
  });

  /// Поднимает ModeScreen с библиотекой; типоразмер выбран сразу
  /// (initialSizeName), если [selected].
  Future<void> pumpScreen(WidgetTester tester, {bool selected = true}) async {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ModeScreen(
          mode: kModes.first, // Цилиндр β
          bus: ParamBus(),
          sizes: store,
          initialSizeName: selected ? size.name : null,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    // Секция «Типоразмер» по умолчанию свёрнута — раскрываем.
    await tester.tap(find.text('Типоразмер').first);
    await tester.pumpAndSettle();
  }

  testWidgets('удаление через UI: диалог подтверждения → запись удаляется '
      'из store', (tester) async {
    await pumpScreen(tester);
    expect(store.find(size.name), isNotNull);

    await tester.tap(find.byTooltip('Удалить типоразмер'));
    await tester.pumpAndSettle();
    expect(find.text('Удалить типоразмер «${size.name}»?'), findsOneWidget);
    expect(find.text('Действие необратимо.'), findsOneWidget);

    await tester.tap(find.text('Удалить'));
    await tester.pump();
    // Удаление из store (in-memory) происходит сразу; запись файла и
    // SnackBar — за пределами FakeAsync-зоны, проверяются отдельно.
    expect(store.find(size.name), isNull);
  });

  testWidgets('отмена в диалоге ничего не удаляет', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.byTooltip('Удалить типоразмер'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(store.find(size.name), isNotNull);
  });

  testWidgets('введённые размеры в форме сохраняются после удаления',
      (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.byTooltip('Удалить типоразмер'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить'));
    await tester.pump();
    // Поля формы остались заполненными значениями удалённого типоразмера.
    expect(find.widgetWithText(TextField, '600'), findsOneWidget);
    expect(find.widgetWithText(TextField, '400'), findsOneWidget);
    expect(find.widgetWithText(TextField, '260'), findsOneWidget);
  });

  testWidgets('без выбранного типоразмера кнопка удаления неактивна',
      (tester) async {
    await pumpScreen(tester, selected: false);
    final button = tester.widget<IconButton>(find.ancestor(
        of: find.byTooltip('Удалить типоразмер'),
        matching: find.byType(IconButton)));
    expect(button.onPressed, isNull);
  });
}
