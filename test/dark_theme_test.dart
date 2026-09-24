import 'dart:math' as math;

import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/main.dart';
import 'package:filter_calculator/theme.dart';
import 'package:filter_calculator/ui/results_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Тёмная тема (#135): проверки, которые доказывают, что приложение
/// действительно переключается на тёмную тему и читается в ней.
///
/// Ключевая ловушка задачи: тест обязан проверять НАСТОЯЩИЙ MaterialApp
/// приложения (buildFilterCalculatorApp из main.dart) и настоящую тему
/// buildAppTheme — а не тему, подставленную в харнесс руками. Иначе тест
/// проходит на конфигурации, которой у пользователя не бывает (#133).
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

  const surfaceDark = Color(0xFF121212);

  test('MaterialApp приложения задаёт darkTheme и ThemeMode.system', () {
    final app = buildFilterCalculatorApp();
    expect(app.darkTheme, isNotNull,
        reason: 'тёмная тема обязана быть задана');
    expect(app.themeMode, ThemeMode.system,
        reason: 'тема следует за системой');
    expect(app.theme!.brightness, Brightness.light);
    expect(app.darkTheme!.brightness, Brightness.dark);
  });

  test('тёмная тема: линии схемы картриджа отличимы от заливки', () {
    final s = buildAppTheme(Brightness.dark).colorScheme;
    // Корпус схемы рисуется заливкой surfaceContainerHighest и обводкой
    // outline (cartridge_diagram.dart). Если их свести к одному цвету —
    // контур сольётся с заливкой; тест обязан покраснеть.
    expect(contrast(s.outline, s.surfaceContainerHighest),
        greaterThanOrEqualTo(3.0),
        reason: 'контур корпуса отличим от заливки (WCAG 1.4.11 ≥ 3:1)');
    // Размерные линии и подписи — onSurfaceVariant на фоне поверхности.
    expect(contrast(s.onSurfaceVariant, s.surface),
        greaterThanOrEqualTo(4.5),
        reason: 'подписи размеров читаемы (текст ≥ 4.5:1)');
  });

  testWidgets('тёмная тема: статусные цвета экранов ≥ 4.5:1', (tester) async {
    late Color ok, warn, err, secondary;
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(Brightness.dark),
      home: Builder(builder: (context) {
        ok = statusOkColor(context);
        warn = statusWarnColor(context);
        err = statusErrorColor(context);
        secondary = statusSecondaryColor(context);
        return const SizedBox();
      }),
    ));
    expect(contrast(ok, surfaceDark), greaterThanOrEqualTo(4.5));
    expect(contrast(warn, surfaceDark), greaterThanOrEqualTo(4.5));
    expect(contrast(err, surfaceDark), greaterThanOrEqualTo(4.5));
    expect(contrast(secondary, surfaceDark), greaterThanOrEqualTo(4.5));
  });

  testWidgets('светлая тема: статусные цвета — прежние литералы',
      (tester) async {
    late Color ok, warn, err, secondary;
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: Builder(builder: (context) {
        ok = statusOkColor(context);
        warn = statusWarnColor(context);
        err = statusErrorColor(context);
        secondary = statusSecondaryColor(context);
        return const SizedBox();
      }),
    ));
    // Светлая тема не меняется (#135): те же литералы, что были.
    expect(ok, Colors.green);
    expect(warn, Colors.amber);
    expect(err, Colors.red);
    expect(secondary, Colors.blueGrey);
  });

  testWidgets('тёмная тема: зоны шкалы скорости используют адаптивные цвета',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(Brightness.dark),
      home: const Scaffold(
        body: ResultsView(
          result: CalcResult(
            filtrationSpeed: 1.5,
            velocityAllowed: 1.0,
            velocityStatus: CheckStatus.warning,
          ),
          isCone: false,
          mode: CalcMode.byBeta,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Идём через настоящий ResultsView. Приватную _SpeedScale напрямую не
    // создаём: находим её 18-пиксельный холст и читаем две зоны из дерева.
    final scale = find.descendant(
      of: find.byType(ResultsView),
      matching: find.byWidgetPredicate(
          (widget) => widget is SizedBox && widget.height == 18),
    );
    expect(scale, findsOneWidget);

    final zoneColors = tester
        .widgetList<Container>(find.descendant(
          of: scale,
          matching: find.byType(Container),
        ))
        .map((container) => container.decoration)
        .whereType<BoxDecoration>()
        .map((decoration) => decoration.color)
        .whereType<Color>()
        .where((color) => color.a < 0.31)
        .toList();
    final context = tester.element(find.byType(ResultsView));
    final expectedOk = statusOkColor(context).withValues(alpha: 0.3);
    final expectedError = statusErrorColor(context).withValues(alpha: 0.3);

    expect(zoneColors, containsAll(<Color>[expectedOk, expectedError]));
    expect(zoneColors, hasLength(2),
        reason: 'у шкалы ровно две полупрозрачные зоны: норма и перегруз');
  });
}
