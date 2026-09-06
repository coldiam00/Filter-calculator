import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/ui/materials_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Виджет-тест меню экрана материалов (#62, #116 ч.2): пункты Excel и JSON
/// на месте; название пункта экспорта Excel зависит от наличия своих записей.
void main() {
  const factoryAssetPath = 'assets/materials_factory.json';

  // Загрузка сторов — реальный файловый IO, поэтому ВНЕ testWidgets
  // (внутри него FakeAsync, реальные Future файловых операций не завершатся).
  late CatalogStore<FilterMaterial> freshStore; // 0 своих записей
  late CatalogStore<FilterMaterial> ownStore; // 1 своя запись

  Future<CatalogStore<FilterMaterial>> makeStore(String prefix) async {
    final dir = Directory.systemTemp.createTempSync(prefix);
    final store = CatalogStore<FilterMaterial>(
      factoryLoader: () async => File(factoryAssetPath).readAsStringSync(),
      workingFileLoader: () async => File('${dir.path}/materials.json'),
      fromJson: FilterMaterial.fromJson,
      toJson: (m) => m.toJson(),
      nameOf: (m) => m.name,
    );
    await store.load();
    return store;
  }

  setUp(() async {
    freshStore = await makeStore('materials_menu_fresh_');
    ownStore = await makeStore('materials_menu_own_');
    await ownStore.add(FilterMaterial(
        name: 'Свой материал', group: '—', density: 200, t: 0.5, perm: 100));
  });

  Future<void> pumpMenu(WidgetTester tester, CatalogStore<FilterMaterial> s) async {
    await tester.pumpWidget(MaterialApp(home: MaterialsScreen(catalog: s)));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
  }

  testWidgets('меню содержит пункты Excel и JSON', (tester) async {
    await pumpMenu(tester, ownStore);

    expect(find.text('Экспорт Excel (.xlsx)'), findsOneWidget);
    expect(find.text('Импорт Excel (.xlsx)'), findsOneWidget);
    // JSON-пункты не удалены.
    expect(find.text('Экспорт JSON'), findsOneWidget);
    expect(find.text('Импорт JSON (заменить)'), findsOneWidget);
  });

  testWidgets('без своих записей пункт называется «Скачать шаблон»',
      (tester) async {
    await pumpMenu(tester, freshStore);

    expect(find.text('Скачать шаблон'), findsOneWidget);
    expect(find.text('Экспорт Excel (.xlsx)'), findsNothing);
  });
}
