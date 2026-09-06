import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/material.dart' as mat;
import 'package:filter_calculator/data/material_excel.dart';
import 'package:filter_calculator/data/param_bus.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/materials_screen.dart';
import 'package:filter_calculator/ui/mode_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Сквозные тесты производственного пути (#116, часть 2, ревью #130):
/// закрепляют НЕ внутренний метод, а то, что реально уходит наружу.
///
/// 1. Excel-экспорт из меню: подменяем path_provider и канал share_plus,
///    нажимаем пункт меню, перехватываем путь файла из вызова шаринга,
///    читаем байты и разбираем parseMaterialsExcel — в файле своя запись,
///    ни одного имени примера нет.
/// 2. Признак демо-данных: поднимаем ModeScreen со справочником, выбираем
///    помеченный материал, «Поделиться → Текстовая сводка», перехватываем
///    текст в канале шаринга — строка есть для примера и нет для
///    пользовательской записи с тем же именем.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Два примера для Excel-теста (фильтр должен выкинуть оба).
  const twoFactory = '{"version":1,"items":['
      '{"name":"М704","group":"Синтетика","density":180,"t":0.46,"perm":215,'
      '"minParticle":"0,3–0,4","efficiency":"13","cleanClass":"—",'
      '"chemResistant":false,"process":"Окраска","hMax":70},'
      '{"name":"М706","group":"Синтетика","density":200,"t":0.5,"perm":150,'
      '"minParticle":"—","efficiency":"—","cleanClass":"—",'
      '"chemResistant":true,"process":"","hMax":50}'
      ']}';

  // Один пример для демо-теста.
  const oneFactory = '{"version":1,"items":['
      '{"name":"М704","group":"Синтетика","density":180,"t":0.46,"perm":215,'
      '"minParticle":"0,3–0,4","efficiency":"13","cleanClass":"—",'
      '"chemResistant":false,"process":"Окраска","hMax":70}'
      ']}';

  late Directory tmpDir;
  late CatalogStore<mat.FilterMaterial> mixedStore; // примеры + своя запись
  late CatalogStore<mat.FilterMaterial> exampleStore; // М704 — пример
  late CatalogStore<mat.FilterMaterial> ownStore; // М704 — своя (вытеснена)

  CatalogStore<mat.FilterMaterial> makeStore(String factory, String prefix) {
    final dir = Directory.systemTemp.createTempSync(prefix);
    return CatalogStore<mat.FilterMaterial>(
      factoryLoader: () async => factory,
      workingFileLoader: () async => File('${dir.path}/m.json'),
      fromJson: mat.FilterMaterial.fromJson,
      toJson: (m) => m.toJson(),
      nameOf: (m) => m.name,
    );
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmpDir = Directory.systemTemp.createTempSync('xppath_');

    mixedStore = makeStore(twoFactory, 'xp_mixed_');
    await mixedStore.load();
    await mixedStore.add(mat.FilterMaterial(
        name: 'Свой', group: '—', density: 200, t: 0.5, perm: 100));

    exampleStore = makeStore(oneFactory, 'xp_ex_');
    await exampleStore.load();

    ownStore = makeStore(oneFactory, 'xp_own_');
    await ownStore.load();
    // Вытеснить пример своей записью с тем же именем.
    await ownStore.remove('М704');
    await ownStore.add(mat.FilterMaterial(
        name: 'М704', group: '—', density: 200, t: 0.5, perm: 100));
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'), null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('dev.fluttercommunity.plus/share'), null);
    await tmpDir.delete(recursive: true);
  });

  void setViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  /// Чередование реальной зоны (dart:io в UI-колбэках) и pump.
  Future<void> pumpReal(WidgetTester tester, [int times = 12]) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
  }

  /// Выбор материала через селектор (по образцу material_selector_line_test).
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

  testWidgets('Excel-экспорт из меню: в файле только своя запись, '
      'имён примеров нет', (tester) async {
    setViewport(tester);
    final tmpPath = tmpDir.path;
    String? sharedPath;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async =>
          call.method == 'getTemporaryDirectory' ? tmpPath : null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'),
      (call) async {
        if (call.method == 'shareFiles') {
          final args = call.arguments as Map;
          sharedPath = (args['paths'] as List).first as String;
        }
        return 'ok';
      },
    );

    await tester
        .pumpWidget(MaterialApp(home: MaterialsScreen(catalog: mixedStore)));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Экспорт Excel (.xlsx)'));
    await tester.pumpAndSettle();
    await pumpReal(tester); // writeAsBytes реального файла

    expect(sharedPath, isNotNull,
        reason: 'файл должен уйти в шаринг (перехват пути не сработал)');
    final bytes = File(sharedPath!).readAsBytesSync();
    final preview = parseMaterialsExcel(bytes, mixedStore);
    expect(preview.errors, isEmpty);
    final names = preview.items.map((m) => m.name).toSet();
    expect(names, {'Свой'},
        reason: 'в выгруженный файл должна попасть только своя запись');
    expect(names, isNot(contains('М704')));
    expect(names, isNot(contains('М706')));
  });

  testWidgets('текстовая сводка: строка про демо-данные есть для примера',
      (tester) async {
    setViewport(tester);
    String? sharedText;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'),
      (call) async {
        if (call.method == 'share') {
          sharedText = (call.arguments as Map)['text'] as String?;
        }
        return 'ok';
      },
    );

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ModeScreen(
                mode: kModes.first, bus: ParamBus(), materials: exampleStore))));
    await tester.pumpAndSettle();

    await selectMaterial(tester, 'М704');
    await tester.tap(find.text('Поделиться'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Текстовая сводка'));
    await tester.pumpAndSettle();
    await pumpReal(tester);

    expect(sharedText, isNotNull, reason: 'сводка должна уйти в шаринг');
    expect(
        sharedText,
        contains('Расчёт выполнен на демонстрационных данных материала, '
            'поставляемых с приложением как пример.'));
  });

  testWidgets('текстовая сводка: строки нет для пользовательской записи '
      'с тем же именем', (tester) async {
    setViewport(tester);
    String? sharedText;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'),
      (call) async {
        if (call.method == 'share') {
          sharedText = (call.arguments as Map)['text'] as String?;
        }
        return 'ok';
      },
    );

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ModeScreen(
                mode: kModes.first, bus: ParamBus(), materials: ownStore))));
    await tester.pumpAndSettle();

    await selectMaterial(tester, 'М704');
    await tester.tap(find.text('Поделиться'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Текстовая сводка'));
    await tester.pumpAndSettle();
    await pumpReal(tester);

    expect(sharedText, isNotNull, reason: 'сводка должна уйти в шаринг');
    expect(sharedText, isNot(contains('Расчёт выполнен на демонстрационных данных')));
  });
}
