import 'dart:io';

import 'package:filter_calculator/data/catalog_store.dart';
import 'package:filter_calculator/data/dust.dart';
import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/ui/dust_screen.dart';
import 'package:filter_calculator/ui/materials_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Отказ платформенного шаринга (#113): четыре пути экспорта — JSON и
/// Excel для материалов и пыли. При отказе плагина share_plus экран не
/// падает, а показывает снекбар.
///
/// JSON-пути (`_export`) до правки вызывали `Share.share` без try вообще —
/// отказ давал непойманное исключение (тест красный до правки). Excel-пути
/// (`_exportExcel`) уже накрыты catch, но не проверены ни одним тестом:
/// тест доказывает, что ловит снятие этого catch.
///
/// Каждый тест ходит производственным путём: тап по пункту меню на
/// настоящем экране, отказ плагина — через перехват канала share_plus.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const materialsAsset = 'assets/materials_factory.json';
  const dustAsset = 'assets/dust_factory.json';

  late Directory tmpDir;
  late CatalogStore<FilterMaterial> materialsStore;
  late CatalogStore<DustType> dustStore;

  CatalogStore<FilterMaterial> makeMaterialStore(String prefix) =>
      CatalogStore<FilterMaterial>(
        factoryLoader: () async => File(materialsAsset).readAsStringSync(),
        workingFileLoader: () async => File(
            '${Directory.systemTemp.createTempSync(prefix).path}/materials.json'),
        fromJson: FilterMaterial.fromJson,
        toJson: (m) => m.toJson(),
        nameOf: (m) => m.name,
      );

  CatalogStore<DustType> makeDustStore(String prefix) => CatalogStore<DustType>(
        factoryLoader: () async => File(dustAsset).readAsStringSync(),
        workingFileLoader: () async =>
            File('${Directory.systemTemp.createTempSync(prefix).path}/dust.json'),
        fromJson: DustType.fromJson,
        toJson: (d) => d.toJson(),
        nameOf: (d) => d.name,
      );

  setUp(() async {
    tmpDir = Directory.systemTemp.createTempSync('share113_');
    materialsStore = makeMaterialStore('share113_mat_');
    await materialsStore.load();
    await materialsStore.add(FilterMaterial(
        name: 'Свой материал', group: '—', density: 200, t: 0.5, perm: 100));
    dustStore = makeDustStore('share113_dust_');
    await dustStore.load();
    await dustStore.add(
        DustType(name: 'Своя пыль', character: 'Мелкая', vNorm: 0.9));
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

  /// Чередование реальной зоны (dart:io в UI-колбэках) и pump — по образцу
  /// dust_menu_excel_test.dart: writeAsBytes реального файла в FakeAsync не
  /// завершается сам.
  Future<void> pumpReal(WidgetTester tester, [int times = 12]) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
  }

  /// Отказ плагина шаринга: канал share_plus отвечает ошибкой.
  void mockShareFailure() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'),
      (call) async => throw PlatformException(
          code: 'share_failed', message: 'нет приложения для шаринга'),
    );
  }

  /// Реальный каталог для временного .xlsx — иначе writeAsBytes упадёт
  /// раньше, чем дело дойдёт до отказа шаринга, и тест проверит не то.
  void mockTempDir() {
    final tmpPath = tmpDir.path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => call.method == 'getTemporaryDirectory' ? tmpPath : null,
    );
  }

  Future<void> openMenu(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(MaterialApp(home: screen));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
  }

  testWidgets('JSON материалов: отказ шаринга — снекбар, не краш',
      (tester) async {
    setViewport(tester);
    mockShareFailure();

    await openMenu(tester, MaterialsScreen(catalog: materialsStore));
    await tester.tap(find.text('Экспорт JSON'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Не удалось отправить справочник материалов'),
        findsOneWidget);
  });

  testWidgets('JSON пыли: отказ шаринга — снекбар, не краш', (tester) async {
    setViewport(tester);
    mockShareFailure();

    await openMenu(tester, DustScreen(catalog: dustStore));
    await tester.tap(find.text('Экспорт JSON'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Не удалось отправить справочник пыли'),
        findsOneWidget);
  });

  testWidgets('Excel материалов: отказ шаринга — «Ошибка экспорта», '
      'а не «выгружены»', (tester) async {
    setViewport(tester);
    mockTempDir();
    mockShareFailure();

    await openMenu(tester, MaterialsScreen(catalog: materialsStore));
    await tester.tap(find.text('Экспорт Excel (.xlsx)'));
    await tester.pumpAndSettle();
    await pumpReal(tester); // writeAsBytes реального файла

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Ошибка экспорта'), findsOneWidget);
    expect(find.textContaining('Выгружены только ваши записи'), findsNothing);
  });

  testWidgets('Excel пыли: отказ шаринга — «Ошибка экспорта», '
      'а не «выгружены»', (tester) async {
    setViewport(tester);
    mockTempDir();
    mockShareFailure();

    await openMenu(tester, DustScreen(catalog: dustStore));
    await tester.tap(find.text('Экспорт Excel (.xlsx)'));
    await tester.pumpAndSettle();
    await pumpReal(tester);

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Ошибка экспорта'), findsOneWidget);
    expect(find.textContaining('Выгружены только ваши записи'), findsNothing);
  });
}
