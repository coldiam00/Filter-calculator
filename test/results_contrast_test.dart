import 'dart:math' as math;

import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/theme.dart';
import 'package:filter_calculator/ui/results_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Контраст статусных цветов (#37): WCAG AA ≥ 4.5:1 в обеих темах
/// (методика issue — на белом и на #121212), статус не передаётся
/// только цветом (иконки/подписи на месте).
void main() {
  double luminance(Color c) {
    double f(double x) =>
        x <= 0.03928 ? x / 12.92 : math.pow((x + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
  }

  double contrast(Color a, Color b) {
    final l1 = luminance(a), l2 = luminance(b);
    final hi = l1 > l2 ? l1 : l2;
    final lo = l1 > l2 ? l2 : l1;
    return (hi + 0.05) / (lo + 0.05);
  }

  /// Отрисовывает ResultsView в теме [dark] и возвращает цвет текста,
  /// содержащего [needle].
  Future<Color> textColor(
    WidgetTester tester,
    String needle, {
    required bool dark,
    CalcResult r = const CalcResult(
      filtrationSpeed: 1.5,
      velocityAllowed: 1.0,
      velocityStatus: CheckStatus.warning,
      pressureStatus: CheckStatus.notApplicable,
    ),
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(Brightness.light),
      darkTheme: buildAppTheme(Brightness.dark),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      home: Scaffold(
        body: SingleChildScrollView(
          child: ResultsView(result: r, isCone: false, mode: CalcMode.byBeta),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final text =
        tester.widget<Text>(find.textContaining(needle).first);
    return text.style!.color!;
  }

  const surfaceLight = Color(0xFFFFFFFF);
  const surfaceDark = Color(0xFF121212);

  for (final dark in [false, true]) {
    final surface = dark ? surfaceDark : surfaceLight;
    final theme = dark ? 'тёмная' : 'светлая';

    testWidgets('$theme тема: warning-статус читаем (≥ 4.5:1)',
        (tester) async {
      final c = await textColor(tester, 'Скорость: внимание', dark: dark);
      expect(contrast(c, surface), greaterThanOrEqualTo(4.5),
          reason: 'цвет ${c.toARGB32()}');
    });

    testWidgets('$theme тема: notApplicable-статус читаем (≥ 4.5:1)',
        (tester) async {
      final c = await textColor(tester, 'Сопротивление: выше допуска',
          dark: dark);
      expect(contrast(c, surface), greaterThanOrEqualTo(4.5),
          reason: 'цвет ${c.toARGB32()}');
    });

    testWidgets('$theme тема: цвет блока ошибок читаем (≥ 4.5:1)',
        (tester) async {
      final c = await textColor(tester, 'Ошибка в исходных данных',
          dark: dark,
          r: const CalcResult(errors: ['H > H_max']));
      expect(contrast(c, surface), greaterThanOrEqualTo(4.5),
          reason: 'цвет ${c.toARGB32()}');
    });
  }

  testWidgets('статус дублируется не только цветом: иконки чипов и '
      'текстовые подписи на месте', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ResultsView(
            result: const CalcResult(
              filtrationSpeed: 1.5,
              velocityAllowed: 1.0,
              velocityStatus: CheckStatus.warning,
              pressureStatus: CheckStatus.notApplicable,
              pleatStatus: PleatStatus.ok,
            ),
            isCone: false,
            mode: CalcMode.byBeta,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    // Иконки всех трёх severity присутствуют в чипах.
    expect(find.byIcon(Icons.warning_amber), findsWidgets);
    expect(find.byIcon(Icons.error_outline), findsWidgets);
    expect(find.byIcon(Icons.check_circle_outline), findsWidgets);
    // Текстовые подписи статусов (не только цвет): блок и чип.
    expect(find.textContaining('Скорость: внимание'), findsWidgets);
    expect(
        find.textContaining('Сопротивление: выше допуска'), findsWidgets);
  });
}
