import 'dart:io';

import 'package:filter_calculator/data/cartridge_size.dart';
import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/mode_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Регрессия #76: плавающий label первого поля каждой сворачиваемой секции
/// не должен пересекаться с заголовком/резюмом ExpansionTile.
/// Проверяются все секции (Типоразмер, Геометрия, Гофрировка, Материал,
/// Условия эксплуатации) в цилиндрическом и конусном режимах.
void main() {
  const sectionTitles = [
    'Типоразмер',
    'Геометрия',
    'Гофрировка',
    'Материал',
    'Условия эксплуатации',
  ];

  late CatalogStore<CartridgeSize> sizes;
  late CatalogStore<FilterMaterial> materials;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    sizes = CatalogStore<CartridgeSize>(
      factoryLoader: () async =>
          File('assets/sizes_factory.json').readAsStringSync(),
      workingFileLoader: () async => File(
          '${Directory.systemTemp.createTempSync('s76_').path}/sizes.json'),
      fromJson: CartridgeSize.fromJson,
      toJson: (s) => s.toJson(),
      nameOf: (s) => s.name,
      factoryItemsKey: 'sizes',
    );
    materials = CatalogStore<FilterMaterial>(
      factoryLoader: () async =>
          File('assets/materials_factory.json').readAsStringSync(),
      workingFileLoader: () async => File(
          '${Directory.systemTemp.createTempSync('m76_').path}/materials.json'),
      fromJson: FilterMaterial.fromJson,
      toJson: (m) => m.toJson(),
      nameOf: (m) => m.name,
    );
    await sizes.load();
    await materials.load();
  });

  Future<void> pumpScreen(WidgetTester tester, ModeDef mode) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ModeScreen(
          mode: mode,
          bus: ParamBus(),
          sizes: sizes,
          materials: materials,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  /// Раскрыть секцию и проверить: Rect плавающего label первого поля
  /// не пересекается с Rect шапки (ListTile) её ExpansionTile.
  Future<void> checkSection(WidgetTester tester, String title) async {
    final titleText = find.text(title).first;
    final tile = find
        .ancestor(
            of: find.text(title).first, matching: find.byType(ExpansionTile))
        .first;
    await tester.ensureVisible(titleText);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    final header =
        find.descendant(of: tile, matching: find.byType(ListTile)).first;
    final decorator = find
        .descendant(of: tile, matching: find.byType(InputDecorator))
        .first;
    await tester.ensureVisible(decorator);
    await tester.pumpAndSettle();

    final labelText =
        tester.widget<InputDecorator>(decorator).decoration.labelText;
    expect(labelText, isNotNull,
        reason: 'секция «$title»: у первого поля нет label');
    final label =
        find.descendant(of: decorator, matching: find.text(labelText!)).first;

    final labelRect = tester.getRect(label);
    final headerRect = tester.getRect(header);
    // #76: на устройстве (реальные метрики шрифта) плавающий label
    // выступает над кромкой поля и при childrenPadding.top = 0 наполовину
    // срезался шапкой. В тестовом окружении (шрифт Ahem) Rect'ы не
    // пересекаются и без правки, поэтому фиксируем структурный инвариант:
    // зазор между шапкой и label не меньше верхнего отступа контента
    // секции (12, как боковые/нижний в _section).
    expect(labelRect.top - headerRect.bottom, greaterThanOrEqualTo(12.0),
        reason: 'секция «$title»: label «$labelText» $labelRect слишком '
            'близко к шапке $headerRect — на устройстве будет срезан');
  }

  for (final mode in [
    kModes.first, // Цилиндр β
    kModes.firstWhere((m) => m.shape == FilterShape.cone), // Конус β
  ]) {
    testWidgets('${mode.shortTitle}: label первого поля не налезает на шапку '
        'во всех секциях', (tester) async {
      await pumpScreen(tester, mode);
      for (final title in sectionTitles) {
        await checkSection(tester, title);
      }
    });
  }
}
