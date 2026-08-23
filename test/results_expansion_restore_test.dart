import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/results_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Восстановление развёрнутости «Промежуточных величин» из
/// SharedPreferences (#66): раньше initiallyExpanded ExpansionTile
/// применялся один раз до прихода prefs и сохранённое состояние
/// игнорировалось.
void main() {
  CalcResult result() => FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 400,
        dIn: 260,
        beta: 7,
        capsHeight: 35,
        gap: 2,
        flow: 600,
        thickness: 0.46,
        permeability: 215,
      ));

  Future<void> pumpResults(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child:
              ResultsView(result: result(), isCone: false, mode: CalcMode.byBeta),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  final detailLabel = find.text('Высота гофры (H)');

  testWidgets('сохранено «раскрыто» — блок раскрыт сразу, без тапа',
      (tester) async {
    SharedPreferences.setMockInitialValues(
        {kResultsDetailsExpandedKey: true});
    await pumpResults(tester);
    expect(detailLabel, findsOneWidget);
  });

  testWidgets('prefs пусты — блок свёрнут, тап раскрывает', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpResults(tester);
    expect(detailLabel, findsNothing);
    await tester.tap(find.text('Промежуточные величины'));
    await tester.pumpAndSettle();
    expect(detailLabel, findsOneWidget);
  });

  testWidgets('сохранено «свёрнуто» — блок остаётся свёрнутым',
      (tester) async {
    SharedPreferences.setMockInitialValues(
        {kResultsDetailsExpandedKey: false});
    await pumpResults(tester);
    expect(detailLabel, findsNothing);
  });

  testWidgets('тап записывает состояние в prefs (поведение #25 сохранено)',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpResults(tester);
    await tester.tap(find.text('Промежуточные величины'));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(kResultsDetailsExpandedKey), isTrue);
  });
}
