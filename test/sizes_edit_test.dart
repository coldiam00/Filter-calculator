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

/// Управление типоразмером (#60): переименование и перезапись
/// «Обновить из текущих размеров» — валидация, сохранение выбора,
/// персистентность.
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
  const other = CartridgeSize(
    name: 'ФВ-600',
    shape: FilterShape.cylinder,
    height: 800,
    capsHeight: 35,
    dOut: 500,
    dIn: 320,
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

  // --- Персистентность: слой данных, реальная зона ---

  test('переименование персистентно после перезагрузки store', () async {
    final dir = Directory.systemTemp.createTempSync('sizes_edit_');
    final store = makeStore(dir);
    await store.load();
    await store.add(size);
    await store.update(
        size.name,
        const CartridgeSize(
            name: 'ФВ-450-усиленный',
            shape: FilterShape.cylinder,
            height: 600,
            capsHeight: 35,
            dOut: 400,
            dIn: 260));
    final store2 = makeStore(dir);
    await store2.load();
    expect(store2.find(size.name), isNull);
    expect(store2.find('ФВ-450-усиленный'), isNotNull);
  });

  test('перезапись размеров персистентна после перезагрузки store',
      () async {
    final dir = Directory.systemTemp.createTempSync('sizes_edit_');
    final store = makeStore(dir);
    await store.load();
    await store.add(size);
    await store.update(
        size.name,
        const CartridgeSize(
            name: 'ФВ-450',
            shape: FilterShape.cylinder,
            height: 650,
            capsHeight: 40,
            dOut: 400,
            dIn: 260));
    final store2 = makeStore(dir);
    await store2.load();
    expect(store2.find(size.name)?.height, 650);
  });

  // --- Виджет-тесты UI ---

  late CatalogStore<CartridgeSize> store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = makeStore(Directory.systemTemp.createTempSync('sizes_edit_'));
    await store.load();
    await store.add(size);
    await store.add(other);
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ModeScreen(
          mode: kModes.first, // Цилиндр β
          bus: ParamBus(),
          sizes: store,
          initialSizeName: size.name,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Типоразмер').first);
    await tester.pumpAndSettle();
  }

  testWidgets('переименование: диалог с текущим именем, запись обновлена',
      (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.byTooltip('Переименовать типоразмер'));
    await tester.pumpAndSettle();
    expect(find.text('Переименовать типоразмер'), findsWidgets);
    // Поле предзаполнено текущим именем.
    expect(find.widgetWithText(TextField, size.name), findsOneWidget);

    await tester.enterText(
        find.widgetWithText(TextField, size.name), 'ФВ-450М');
    await tester.tap(find.text('Переименовать'));
    await tester.pump();
    // In-memory обновление происходит до файлового await (FakeAsync).
    expect(store.find('ФВ-450М'), isNotNull);
    expect(store.find(size.name), isNull);
  });

  testWidgets('конфликт имён при переименовании блокируется сообщением',
      (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.byTooltip('Переименовать типоразмер'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, size.name), other.name);
    await tester.tap(find.text('Переименовать'));
    await tester.pumpAndSettle();
    expect(find.textContaining('уже есть в библиотеке'), findsOneWidget);
    // Записи не изменились.
    expect(store.find(size.name), isNotNull);
    expect(store.find(other.name), isNotNull);
  });

  testWidgets('обновить из текущих размеров: подтверждение перезаписывает '
      'запись', (tester) async {
    await pumpScreen(tester);
    // Меняем высоту в поле формы.
    await tester.enterText(
        find.widgetWithText(TextField, '600').first, '650');
    await tester.pump();

    await tester.tap(find.byTooltip('Обновить из текущих размеров'));
    await tester.pumpAndSettle();
    expect(find.text('Записать текущие размеры в «${size.name}»?'),
        findsOneWidget);

    await tester.tap(find.text('Записать'));
    await tester.pump();
    expect(store.find(size.name)?.height, 650);
  });

  testWidgets('отмена перезаписи оставляет запись без изменений',
      (tester) async {
    await pumpScreen(tester);
    await tester.enterText(
        find.widgetWithText(TextField, '600').first, '650');
    await tester.pump();
    await tester.tap(find.byTooltip('Обновить из текущих размеров'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(store.find(size.name)?.height, 600);
  });
}
