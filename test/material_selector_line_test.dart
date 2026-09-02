// #120: строка под селектором материала — группа участвует по общему
// правилу «пусто» (FilterMaterial.isBlank в lib/data/material.dart):
// '—', '' и пробелы не дают ведущего прочерка и висящего «·».
// Класс очистки в этой строке не участвует (задача про единство
// правила, а не про одинаковость строк).
//
// Харнесс — по образцу material_dropdown_test.dart (#115).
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

  late Directory dir;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('mat120_');
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  // Материалы без tMax/chemResistant: строка под селектором состоит
  // только из группы (если есть) и проницаемости.
  const json = '{"version":1,"items":['
      '{"name":"Тест-прочерк","group":"—","density":250,"t":0.6,"perm":130,'
      '"minParticle":"—","efficiency":"—","cleanClass":"—","process":""},'
      '{"name":"Тест-пусто","group":"","density":250,"t":0.6,"perm":130,'
      '"minParticle":"—","efficiency":"—","cleanClass":"","process":""},'
      '{"name":"Тест-пробелы","group":"  ","density":250,"t":0.6,"perm":130,'
      '"minParticle":"—","efficiency":"—","cleanClass":"—","process":""},'
      '{"name":"Тест-группа","group":"Целлюлоза","density":250,"t":0.6,'
      '"perm":130,"minParticle":"—","efficiency":"—","cleanClass":"G4",'
      '"process":""}'
      ']}';

  CatalogStore<mat.FilterMaterial> makeStore() =>
      CatalogStore<mat.FilterMaterial>(
        factoryLoader: () async => json,
        workingFileLoader: () async => File('${dir.path}/m.json'),
        fromJson: mat.FilterMaterial.fromJson,
        toJson: (m) => m.toJson(),
        nameOf: (m) => m.name,
        factoryItemsKey: 'items',
      );

  Future<void> pumpScreen(
    WidgetTester tester,
    CatalogStore<mat.FilterMaterial> store,
  ) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => store.load());
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ModeScreen(
          mode: kModes.first,
          bus: ParamBus(),
          materials: store,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  /// Выбор материала через селектор: развернуть секцию «Материал»,
  /// открыть список, тапнуть пункт по имени. Тап по заголовку —
  /// идемпотентный: развёрнутую секцию повторный тап сворачивает.
  Future<void> selectMaterial(WidgetTester tester, String name) async {
    if (find.byType(DropdownButtonFormField<String>).evaluate().isEmpty) {
      final header = find.text('Материал').first;
      await tester.ensureVisible(header);
      await tester.pumpAndSettle();
      await tester.tap(header);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(name).last);
    await tester.pumpAndSettle();
  }

  testWidgets('group «—»: строка начинается с «P = », без прочерка и «·»',
      (tester) async {
    await pumpScreen(tester, makeStore());
    await selectMaterial(tester, 'Тест-прочерк');
    expect(find.text('P = 130 л/(м²·с)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('group «» и «  »: то же — строка начинается с «P = »',
      (tester) async {
    await pumpScreen(tester, makeStore());
    await selectMaterial(tester, 'Тест-пусто');
    expect(find.text('P = 130 л/(м²·с)'), findsOneWidget);
    await selectMaterial(tester, 'Тест-пробелы');
    expect(find.text('P = 130 л/(м²·с)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('непустая группа: строка не изменилась, дословно; '
      'класс очистки в ней не участвует', (tester) async {
    await pumpScreen(tester, makeStore());
    // У «Тест-группа» cleanClass = G4: точное совпадение строки
    // подтверждает, что класс сюда не добавился.
    await selectMaterial(tester, 'Тест-группа');
    expect(find.text('Целлюлоза · P = 130 л/(м²·с)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
