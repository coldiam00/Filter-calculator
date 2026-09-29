// #137: экран «О калькуляторе» — легенда величин.
//
// Производственный путь: настоящее приложение (FilterCalculatorApp),
// экран открывается кнопкой в меню, разделы разворачиваются, статьи видны.
// Подписи полей на экране — из FieldDef; обе темы и узкий экран — без
// переполнений (takeException).
import 'dart:io';

import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/main.dart';
import 'package:filter_calculator/theme.dart';
import 'package:filter_calculator/ui/about_screen.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:filter_calculator/ui/legend.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  late Directory docs;

  setUp(() {
    docs = Directory.systemTemp.createTempSync('legend137_');
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Калькулятор фильтров',
      packageName: 'com.profilters.filter_calculator',
      version: '2.6.0',
      buildNumber: '1',
      buildSignature: '',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, (call) async => docs.path);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, null);
    docs.deleteSync(recursive: true);
  });

  final sectionTitles = [for (final s in buildLegend()) s.title];

  /// Развернуть все разделы легенды по очереди.
  /// Развернуть все разделы легенды по очереди: список ленивый, до
  /// раздела прокручиваем, пока он не построится.
  Future<void> expandAll(WidgetTester tester) async {
    for (final title in sectionTitles) {
      final tile = find.text(title);
      await tester.scrollUntilVisible(tile, 200,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
    }
  }

  Future<void> pumpAbout(WidgetTester tester,
      {Size size = const Size(900, 2400), ThemeData? theme}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: theme,
      home: const Scaffold(body: AboutScreen()),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'производственный путь: экран из меню, раздел разворачивается, '
      'статья поля видна', (tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const FilterCalculatorApp());
    // Справочники и база грузятся с диска (реальная зона); индикатор
    // загрузки крутится, поэтому кадры — фиксированным pump, не settle.
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.byTooltip('О калькуляторе'));
    // Кадр на переход, затем анимация маршрута.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('О калькуляторе'), findsOneWidget);
    expect(find.text('Что нового в 2.0'), findsNothing);
    for (final title in sectionTitles) {
      expect(find.text(title), findsOneWidget, reason: title);
    }

    final dOut = kModes.first.fields.firstWhere((f) => f.key == 'dOut');
    final title = '${dOut.label} · ${dOut.unit}';
    expect(find.text(title), findsNothing, reason: 'раздел свёрнут');
    await tester.tap(find.text('Что вы вводите — геометрия'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(title), findsOneWidget);
    expect(find.text('Наружный диаметр пакета гофр, замер.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('на экране нет «Что нового в 2.0» и прежних разделов',
      (tester) async {
    // Проверка до прокрутки: список ленивый, верх после прокрутки
    // выгружается и находить было бы нечего.
    await pumpAbout(tester);
    void noOldSections() {
      expect(find.text('Что нового в 2.0'), findsNothing);
      expect(find.text('Режимы расчёта'), findsNothing);
      expect(find.text('Скорость фильтрации'), findsNothing);
      expect(find.text('Контроль'), findsNothing);
    }

    expect(find.text('Поделиться программой'), findsOneWidget,
        reason: 'проверяем верх экрана, он построен');
    noOldSections();
    await expandAll(tester);
    noOldSections();
  });

  testWidgets('подпись и единица каждого поля на экране — из FieldDef',
      (tester) async {
    await pumpAbout(tester);
    final shown = <String>{};
    // Список ленивый: статьи раздела проверяются сразу после его
    // раскрытия, пока они построены.
    for (final section in buildLegend()) {
      final tile = find.text(section.title);
      await tester.scrollUntilVisible(tile, 200,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      for (final a in section.articles.where((a) => a.fieldKey != null)) {
        final title = fieldArticleTitle(a.fieldKey!);
        await tester.scrollUntilVisible(find.text(title), 200,
            scrollable: find.byType(Scrollable).first);
        expect(find.text(title), findsOneWidget, reason: a.fieldKey);
        shown.add(a.fieldKey!);
      }
    }
    for (final f in legendInputFields) {
      expect(shown, contains(f.key));
      expect(fieldArticleTitle(f.key), contains(f.label), reason: f.key);
    }
  });

  testWidgets('числа умолчаний на экране — из констант', (tester) async {
    await pumpAbout(tester);
    await expandAll(tester);
    String n(double v) =>
        v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();
    expect(
        find.textContaining(
            'По умолчанию ${n(kDefaultConstructionC)} Па на м/мин'),
        findsOneWidget);
    expect(
        find.textContaining(
            'по умолчанию ${kDefaultVelocityCeiling.toStringAsFixed(1)}'),
        findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('тема $brightness, узкий экран: все разделы без переполнений',
        (tester) async {
      await pumpAbout(tester,
          size: const Size(320, 640), theme: buildAppTheme(brightness));
      expect(tester.takeException(), isNull);
      await expandAll(tester);
      expect(tester.takeException(), isNull);
    });
  }
}
