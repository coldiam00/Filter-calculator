import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/results_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// #119, часть 2, раздел E3: на экране результата W_in овала подписан
/// «минимум на концах большой оси» (у цилиндра/конуса — прежняя подпись).
/// Закрепляет производственный путь: текст, который реально выводит виджет.
void main() {
  testWidgets('овал: W_in подписан «минимум на концах большой оси»',
      (tester) async {
    final r = FilterCalculator.calculate(const CalcInputs(
      shape: FilterShape.oval,
      mode: CalcMode.byBeta,
      height: 660,
      capsHeight: 26,
      aOut: 365,
      bOut: 289,
      aIn: 288.8,
      bIn: 212.8,
      beta: 7,
    ));
    SharedPreferences.setMockInitialValues({kResultsDetailsExpandedKey: true});
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ResultsView(
            result: r,
            isCone: false,
            isOval: true,
            mode: CalcMode.byBeta,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(
      find.text('Шаг у сердцевины — минимум на концах большой оси (W_in)'),
      findsOneWidget,
    );
  });

  testWidgets('цилиндр: подпись W_in прежняя (минимум не упоминается)',
      (tester) async {
    final r = FilterCalculator.calculate(const CalcInputs(
      shape: FilterShape.cylinder,
      mode: CalcMode.byBeta,
      height: 600,
      capsHeight: 35,
      dOut: 400,
      dIn: 260,
      beta: 7,
    ));
    SharedPreferences.setMockInitialValues({kResultsDetailsExpandedKey: true});
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ResultsView(
            result: r,
            isCone: false,
            isOval: false,
            mode: CalcMode.byBeta,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Шаг у сердцевины (W_in)'), findsOneWidget);
    expect(find.textContaining('минимум на концах большой оси'), findsNothing);
  });
}
