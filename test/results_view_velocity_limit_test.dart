import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/results_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Экранная половина шагов 4–5 из #117: причина ограничения v_доп и
/// «чистый картридж — X Па из ваших Y» закреплены на уровне виджета.
///
/// Отчёт ловит побайтный голден (unified_pleat_input_test), а экран до этих
/// тестов не был закреплён ничем: снятие причины со строки или возврат
/// прежнего «допустимо N Па» оставляли весь набор зелёным. Эти тесты
/// проверяют ровно то, что виджет реально выводит (find.textContaining по
/// отрисованному дереву), а не что вернула velocityLimitExplanation.
void main() {
  Future<void> pump(WidgetTester tester, CalcResult r,
      {double? dpAllowed}) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ResultsView(
            result: r,
            isCone: false,
            mode: CalcMode.byBeta,
            dpAllowed: dpAllowed,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  group('причина ограничения v_доп на экране (#117, шаг 4)', () {
    testWidgets('потолок: причина и две несработавшие величины', (tester) async {
      await pump(tester, const CalcResult(
        filtrationSpeed: 1.0,
        velocityAllowed: 0.8,
        velocityByPressure: 5.45,
        velocityByDustNorm: 0.9,
        velocityCeiling: 0.8,
        velocityLimit: VelocityLimit.ceiling,
      ));
      expect(find.textContaining('упёрлось в предельную нагрузку'),
          findsOneWidget);
      expect(find.textContaining('по ΔP₀ было бы 5.45'), findsOneWidget);
      expect(find.textContaining('по норме для этой пыли 0.90'), findsOneWidget);
    });

    testWidgets('норма по пыли: причина показана', (tester) async {
      await pump(tester, const CalcResult(
        filtrationSpeed: 1.0,
        velocityAllowed: 0.5,
        velocityByPressure: 5.45,
        velocityByDustNorm: 0.5,
        velocityCeiling: 1.2,
        velocityLimit: VelocityLimit.dustNorm,
      ));
      expect(find.textContaining('упёрлось в норму по типу пыли'), findsOneWidget);
    });

    testWidgets('ΔP₀: причина показана', (tester) async {
      await pump(tester, const CalcResult(
        filtrationSpeed: 1.0,
        velocityAllowed: 0.9,
        velocityByPressure: 0.9,
        velocityByDustNorm: 1.0,
        velocityCeiling: 1.2,
        velocityLimit: VelocityLimit.pressure,
      ));
      expect(find.textContaining('упёрлось в ограничение по ΔP₀'), findsOneWidget);
    });

    testWidgets('статика: норма не применяется, а не числом', (tester) async {
      await pump(tester, const CalcResult(
        filtrationSpeed: 1.0,
        velocityAllowed: 1.2,
        velocityByPressure: 5.45,
        velocityByDustNorm: null, // статика — норма не применяется
        velocityCeiling: 1.2,
        velocityLimit: VelocityLimit.ceiling,
      ));
      expect(find.textContaining('норма по пыли не применяется'), findsOneWidget);
      expect(find.textContaining('по норме для этой пыли'), findsNothing);
    });
  });

  group('проверка ΔP₀ на экране (#117, шаг 5)', () {
    testWidgets('«чистый картридж — X Па из ваших Y» вместо «допустимо»',
        (tester) async {
      await pump(tester, const CalcResult(
        filtrationSpeed: 1.0,
        velocityAllowed: 1.2,
        pressureDropTotal: 30.8,
      ), dpAllowed: 150);
      expect(
        find.textContaining(
            'чистый картридж на этой скорости — 30.8 Па из ваших 150'),
        findsOneWidget,
      );
    });
  });
}
