import 'package:filter_calculator/engine/calculator.dart';
import 'package:flutter_test/flutter_test.dart';

/// #119, proof #1: проверочный набор из ТЗ (серийный Donaldson DFO,
/// приведённый к согласованной геометрии) воспроизводится по всем строкам
/// таблицы. Числа — из ТЗ и docs/Овальные-картриджи-Donaldson.md.
///
/// P_out, P_in, ρ_min — через статические функции ядра (те же, что ядро
/// вызывает в ветке овала); N, W, W_факт, A_факт, β, W_in_min — поля
/// CalcResult.
void main() {
  CalcInputs dfo({double? pOutMeasured}) => CalcInputs(
        shape: FilterShape.oval,
        mode: CalcMode.byArea,
        height: 660,
        aOut: 365,
        bOut: 289,
        aIn: 288.8,
        bIn: 212.8,
        targetArea: 17.7,
        thickness: 0.46,
        capsHeight: 26,
        gap: 2.0,
        pOutMeasured: pOutMeasured,
      );

  test('проверочный набор DFO: периметры, ρ_min и H', () {
    // Полуоси: a = 365/2 = 182.5, b = 289/2 = 144.5.
    const a = 365 / 2, b = 289 / 2;
    final pOut = FilterCalculator.ramanujanPerimeter(a, b);
    expect(pOut, closeTo(1030.7720, 5e-4), reason: 'P_out (Раманужан II)');
    expect(FilterCalculator.steinerInnerPerimeter(pOut, 38.1),
        closeTo(791.3826, 5e-4), reason: 'P_in (Штейнер)');
    expect(FilterCalculator.minCurvatureRadius(a, b), closeTo(114.412, 5e-4),
        reason: 'ρ_min = b²/a');
    // Вырожденный эллипс даёт ровно π·D — опора для proof #2.
    final deg = FilterCalculator.ramanujanPerimeter(200, 200);
    expect(deg, 400 * 3.141592653589793, reason: 'Раманужан при a==b = π·D');
  });

  test('проверочный набор DFO: поля результата', () {
    final r = FilterCalculator.calculate(dfo());
    expect(r.errors, isEmpty, reason: 'набор из ТЗ считается без ошибок');

    expect(r.pleatHeight, closeTo(38.1, 1e-9), reason: 'H');
    expect(r.workingLength, closeTo(634, 1e-9), reason: 'L_раб = 660 − 26');
    expect(r.pitchCalc, closeTo(2.8153, 5e-4), reason: 'W расчётный');
    expect(r.pleatCount, 366, reason: 'N');
    expect(r.pitchFact, closeTo(2.8163, 5e-4), reason: 'W_факт');
    expect(r.area, closeTo(17.6938, 5e-4), reason: 'A_факт');
    expect(r.betaFact, closeTo(13.528, 5e-4), reason: 'β');
    expect(r.pitchInner, closeTo(1.8785, 5e-4), reason: 'W_in_min');

    // Контрольная точка: W_in среднее (P_in/N) на 15 % больше минимума.
    final pOut = FilterCalculator.ramanujanPerimeter(365 / 2, 289 / 2);
    final pIn = FilterCalculator.steinerInnerPerimeter(pOut, 38.1);
    final wInMean = pIn / r.pleatCount!;
    expect(wInMean, closeTo(2.1622, 5e-4), reason: 'W_in среднее = P_in/N');
    expect(wInMean / r.pitchInner!, closeTo(1.151, 5e-3),
        reason: 'среднее на ~15 % больше минимума');

    // Смыкание: W_in_min = 1.88 < 2t + gap = 2.92 → предупреждение
    // (так и должно быть, умолчание gap = 2 консервативно).
    expect(r.pleatStatus, PleatStatus.warning);
    expect(r.pitchInnerMin, closeTo(2.92, 1e-9), reason: '2·0.46 + 2.0');

    // У овала нет опорного диаметра.
    expect(r.densityRefDiameter, isNull);
  });
}
