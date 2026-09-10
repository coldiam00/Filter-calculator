import 'package:filter_calculator/engine/calculator.dart';
import 'package:flutter_test/flutter_test.dart';

/// #119, контрольные проверки части 1:
///  - расхождение отступа по осям > 10 % от H → ошибка расчёта с внятным
///    текстом (набор «OD 14.4 / ID 11.4»);
///  - смыкание считается по минимуму W_in_min, а не по среднему P_in/N;
///  - pOutMeasured перекрывает Раманужана и входит в N и в Штейнер.
void main() {
  test('расхождение осей > 10 % от H — ошибка с внятным текстом', () {
    // «OD 14.4 / ID 11.4»: 366×290 наружные, 290×290 внутренние.
    // Одна ось уменьшается на 76 мм, другая — на 0 (артефакт шаблона).
    final r = FilterCalculator.calculate(const CalcInputs(
      shape: FilterShape.oval,
      mode: CalcMode.byBeta,
      height: 660,
      aOut: 366,
      bOut: 290,
      aIn: 290,
      bIn: 290,
      beta: 7,
    ));
    expect(r.errors, isNotEmpty);
    expect(r.errors.any((e) => e.contains('оси уменьшаются несогласованно')),
        isTrue,
        reason: 'текст ошибки должен называть причину');
    // На расчёт ошибка не влияет на прочие поля: H считается по большой оси.
    expect(r.pleatHeight, closeTo(38, 1e-9));
  });

  test('согласованные оси не дают ошибки (эталон DFO)', () {
    final r = FilterCalculator.calculate(const CalcInputs(
      shape: FilterShape.oval,
      mode: CalcMode.byBeta,
      height: 660,
      aOut: 365,
      bOut: 289,
      aIn: 288.8,
      bIn: 212.8,
      beta: 13.5,
    ));
    expect(r.errors, isEmpty);
  });

  test('смыкание по W_in_min: среднее проходит, минимум — нет', () {
    // DFO с gap = 1.0 и толщиной 0.5 → 2t + gap = 2.0.
    // Среднее P_in/N ≈ 2.162 ≥ 2.0 (прошло бы), минимум W_in_min ≈ 1.878 < 2.0.
    final r = FilterCalculator.calculate(const CalcInputs(
      shape: FilterShape.oval,
      mode: CalcMode.byArea,
      height: 660,
      aOut: 365,
      bOut: 289,
      aIn: 288.8,
      bIn: 212.8,
      targetArea: 17.7,
      thickness: 0.5,
      capsHeight: 26,
      gap: 1.0,
    ));
    expect(r.errors, isEmpty);

    final min = r.pitchInner!;
    final threshold = r.pitchInnerMin!; // 2·0.5 + 1.0 = 2.0
    expect(threshold, closeTo(2.0, 1e-9));

    // Минимум — ниже порога → предупреждение.
    expect(min, lessThan(threshold));
    expect(r.pleatStatus, PleatStatus.warning);

    // Среднее (P_in/N) — выше порога: прежняя логика смыкание бы НЕ поймала.
    final pOut = FilterCalculator.ramanujanPerimeter(365 / 2, 289 / 2);
    final pIn = FilterCalculator.steinerInnerPerimeter(pOut, 38.1);
    final mean = pIn / r.pleatCount!;
    expect(mean, greaterThan(threshold),
        reason: 'среднее проходит, минимум нет — смыкание обязано смотреть '
            'на минимум');
  });

  test('pOutMeasured перекрывает Раманужана и входит в N и в Штейнер', () {
    const h = 38.1;

    // byN: W_факт = pOut/N напрямую показывает, что pOut = измеренный.
    final byN = FilterCalculator.calculate(const CalcInputs(
      shape: FilterShape.oval,
      mode: CalcMode.byN,
      height: 660,
      aOut: 365,
      bOut: 289,
      aIn: 288.8,
      bIn: 212.8,
      pleatCount: 100,
      pOutMeasured: 1000,
      thickness: 0.46,
      capsHeight: 26,
    ));
    expect(byN.pitchFact, closeTo(10.0, 1e-12),
        reason: 'W_факт = измеренный/N = 1000/100 = 10.0 '
            '(Раманужан дал бы 10.3077)');

    // Штейнер: P_in = измеренный − 2πH.
    expect(FilterCalculator.steinerInnerPerimeter(1000, h),
        closeTo(1000 - 2 * 3.141592653589793 * h, 1e-9));

    // N зависит от измеренного периметра (byArea): 1500 вместо Раманужана.
    final ram = FilterCalculator.calculate(const CalcInputs(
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
    ));
    final meas = FilterCalculator.calculate(const CalcInputs(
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
      pOutMeasured: 1500,
    ));
    expect(ram.pleatCount, 366, reason: 'Раманужан даёт N = 366');
    expect(meas.pleatCount, isNot(366),
        reason: 'измеренный периметр меняет N');
    expect(meas.pitchFact, closeTo(1500 / meas.pleatCount!, 1e-9),
        reason: 'W_факт = измеренный/N');
  });
}
