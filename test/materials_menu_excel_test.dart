import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/ui/materials_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Виджет-тест меню экрана материалов (#62): пункты Excel присутствуют,
/// JSON-пункты на месте.
void main() {
  const factoryAssetPath = 'assets/materials_factory.json';

  // Загрузка стора — реальный файловый IO, поэтому ВНЕ testWidgets
  // (внутри него FakeAsync, реальные Future файловых операций не завершатся).
  late CatalogStore<FilterMaterial> store;

  setUp(() async {
    final dir = Directory.systemTemp.createTempSync('materials_menu_test_');
    store = CatalogStore<FilterMaterial>(
      factoryLoader: () async => File(factoryAssetPath).readAsStringSync(),
      workingFileLoader: () async => File('${dir.path}/materials.json'),
      fromJson: FilterMaterial.fromJson,
      toJson: (m) => m.toJson(),
      nameOf: (m) => m.name,
    );
    await store.load();
  });

  testWidgets('меню содержит пункты Excel и JSON', (tester) async {
    await tester.pumpWidget(MaterialApp(home: MaterialsScreen(catalog: store)));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();

    expect(find.text('Экспорт Excel (.xlsx)'), findsOneWidget);
    expect(find.text('Импорт Excel (.xlsx)'), findsOneWidget);
    // JSON-пункты не удалены.
    expect(find.text('Экспорт JSON'), findsOneWidget);
    expect(find.text('Импорт JSON (заменить)'), findsOneWidget);
  });
}
