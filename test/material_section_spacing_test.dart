// #131 (п.2): подпись «Толщина материала (t)» не должна налезать на рамку
// выпадающего списка «Материал», пока материал не выбран. Проверка —
// прямоугольники рамки селектора и подписи поля толщины не пересекаются
// (tester.getRect, а не «на глаз»). Дополнительно — та же геометрия в
// тёмной теме и при выбранном материале (там порядок элементов иной).
//
// ВАЖНО: тема в харнессе обязана повторять тему приложения
// (inputDecorationTheme: OutlineInputBorder + filled: true) — без filled:true
// плавающий label при пустом поле не поднимается к рамке, и тест ложно
// зеленеет на дефолтной теме MaterialApp.
import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/material.dart' as mat;
import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/mode_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Один материал — для состояния «выбран» через шину.
  const factoryJson = '{"version":1,"items":['
      '{"name":"М704","group":"Синтетика","density":180,"t":0.46,"perm":215,'
      '"minParticle":"0,3–0,4","efficiency":"13","cleanClass":"—",'
      '"chemResistant":false,"process":"Окраска","hMax":70}]}';

  late Directory dir;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('mat131_');
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  CatalogStore<mat.FilterMaterial> makeStore() =>
      CatalogStore<mat.FilterMaterial>(
        factoryLoader: () async => factoryJson,
        workingFileLoader: () async => File('${dir.path}/m.json'),
        fromJson: mat.FilterMaterial.fromJson,
        toJson: (m) => m.toJson(),
        nameOf: (m) => m.name,
      );

  // Тема приложения (lib/main.dart) в нужной яркости.
  ThemeData appTheme(Brightness brightness) => ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1565C0),
          brightness: brightness,
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
          filled: true,
        ),
        cardTheme: const CardThemeData(elevation: 1, margin: EdgeInsets.zero),
      );

  Future<void> pumpScreen(
    WidgetTester tester, {
    required CatalogStore<mat.FilterMaterial> materials,
    ParamBus? bus,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    // Загрузка стора — в реальной зоне событий (FakeAsync-ловушка).
    await tester.runAsync(() => materials.load());
    await tester.pumpWidget(MaterialApp(
      theme: appTheme(brightness),
      home: Scaffold(
        body: ModeScreen(
          mode: kModes.first,
          bus: bus ?? ParamBus(),
          materials: materials,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> expandMaterialSection(WidgetTester tester) async {
    final header = find.text('Материал').first;
    await tester.ensureVisible(header);
    await tester.pumpAndSettle();
    await tester.tap(header);
    await tester.pumpAndSettle();
  }

  testWidgets('материал не выбран: подпись толщины не пересекает рамку '
      'селектора (светлая тема)', (tester) async {
    await pumpScreen(tester, materials: makeStore());
    await expandMaterialSection(tester);

    final dropdownRect =
        tester.getRect(find.byType(DropdownButtonFormField<String>));
    final labelRect = tester.getRect(find.text('Толщина материала (t)'));
    expect(dropdownRect.overlaps(labelRect), isFalse,
        reason: 'подпись «Толщина материала (t)» не должна налезать на '
            'рамку выпадающего списка «Материал»');
  });

  testWidgets('материал не выбран: то же в тёмной теме', (tester) async {
    await pumpScreen(tester, materials: makeStore(), brightness: Brightness.dark);
    await expandMaterialSection(tester);

    final dropdownRect =
        tester.getRect(find.byType(DropdownButtonFormField<String>));
    final labelRect = tester.getRect(find.text('Толщина материала (t)'));
    expect(dropdownRect.overlaps(labelRect), isFalse,
        reason: 'в тёмной теме подпись толщины тоже не должна налезать на '
            'рамку селектора');
  });

  testWidgets('материал выбран: подпись толщины не пересекает рамку '
      'селектора', (tester) async {
    final bus = ParamBus()..update('material', 'М704', 'test');
    await pumpScreen(tester, materials: makeStore(), bus: bus);
    await expandMaterialSection(tester);

    // Порядок элементов иной: между селектором и полем — строка сводки.
    expect(find.textContaining('Синтетика'), findsOneWidget);
    final dropdownRect =
        tester.getRect(find.byType(DropdownButtonFormField<String>));
    final labelRect = tester.getRect(find.text('Толщина материала (t)'));
    expect(dropdownRect.overlaps(labelRect), isFalse,
        reason: 'при выбранном материале подпись толщины не должна налезать '
            'на рамку селектора');
  });
}
