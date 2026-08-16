import 'package:filter_calculator/engine/calculator.dart';
import 'package:flutter_test/flutter_test.dart';

/// Эталонные значения — из «Калькулятор фильтров 4.2.xlsx»
/// (вычисленные значения ячеек при входных данных по умолчанию).
void main() {
  const eps = 1e-9;

  group('Цилиндр_β (прямой режим)', () {
    final r = FilterCalculator.calculate(const CalcInputs(
      shape: FilterShape.cylinder,
      mode: CalcMode.byBeta,
      height: 600,
      dOut: 400,
      dIn: 260,
      beta: 7,
      thickness: 0.6,
      gap: 2,
      flow: 3000,
      vTarget: 1.0,
      vMax: 1.3,
    ));

    test('геометрия', () {
      expect(r.pleatHeight, closeTo(70, eps));
      expect(r.workingLength, closeTo(600, eps));
      expect(r.pitchCalc, closeTo(10, eps));
      expect(r.pleatCount, 125);
      expect(r.pitchFact, closeTo(10.053096491487338, eps));
      expect(r.betaFact, closeTo(6.963028760270421, eps));
      expect(r.pleatLength, closeTo(140.36048143643265, eps));
      expect(r.totalLength, closeTo(17.54506017955408, eps));
    });

    test('площадь и скорость', () {
      expect(r.area, closeTo(10.527036107732448, eps));
      expect(r.areaEff, closeTo(10.527036107732448, eps));
      expect(r.filtrationSpeed, closeTo(4.749674978627022, eps));
      expect(r.areaRequired, closeTo(50, eps));
      expect(r.flowMax, closeTo(631.6221664639469, eps));
      expect(r.speedStatus, SpeedStatus.overload);
    });

    test('контроль', () {
      expect(r.pitchInner, closeTo(6.534512719466769, eps));
      expect(r.pitchInnerMin, closeTo(3.2, eps));
      expect(r.pleatStatus, PleatStatus.ok);
      expect(r.errors, isEmpty);
    });
  });

  group('Цилиндр_S (обратный режим)', () {
    final r = FilterCalculator.calculate(const CalcInputs(
      shape: FilterShape.cylinder,
      mode: CalcMode.byArea,
      height: 660,
      dOut: 350,
      dIn: 260,
      targetArea: 10,
      thickness: 0.6,
      gap: 2,
      flow: 800,
      vTarget: 1.0,
      vMax: 1.3,
    ));

    test('геометрия', () {
      expect(r.pleatHeight, closeTo(45, eps));
      expect(r.workingLength, closeTo(660, eps));
      expect(r.pitchCalc, closeTo(6.548638156730281, eps));
      expect(r.pleatCount, 167);
      expect(r.pitchFact, closeTo(6.584176220098368, eps));
      expect(r.betaFact, closeTo(6.834567984774821, eps));
      expect(r.pleatLength, closeTo(90.24051959345817, eps));
      expect(r.totalLength, closeTo(15.070166772107516, eps));
    });

    test('площадь и скорость', () {
      expect(r.area, closeTo(9.946310069590961, eps));
      expect(r.areaDeviation, closeTo(-0.00536899304090388, eps));
      expect(r.filtrationSpeed, closeTo(1.3405306329728832, eps));
      expect(r.areaRequired, closeTo(13.333333333333334, eps));
      expect(r.flowMax, closeTo(596.7786041754576, eps));
      expect(r.speedStatus, SpeedStatus.overload);
    });

    test('контроль', () {
      expect(r.pitchInner, closeTo(4.891102334930217, eps));
      expect(r.pleatStatus, PleatStatus.ok);
      expect(r.errors, isEmpty);
    });
  });

  group('Конус_β (прямой режим)', () {
    final r = FilterCalculator.calculate(const CalcInputs(
      shape: FilterShape.cone,
      mode: CalcMode.byBeta,
      height: 1000,
      dOutTop: 338,
      dOutBottom: 225,
      dInBottom: 135.47,
      beta: 3,
      thickness: 0.6,
      gap: 2,
      flow: 300,
      vTarget: 1.0,
      vMax: 1.3,
    ));

    test('геометрия', () {
      expect(r.pleatHeight, closeTo(44.765, eps));
      expect(r.coneSlant, closeTo(1001.5948532216008, eps));
      expect(r.workingLength, closeTo(1001.5948532216008, eps));
      expect(r.dEff, closeTo(281.5, eps));
      expect(r.pitchCalc, closeTo(14.921666666666667, eps));
      expect(r.pleatCount, 59);
      expect(r.pitchFact, closeTo(14.989124270941131, eps));
      expect(r.betaFact, closeTo(2.986498690039169, eps));
      expect(r.pleatLength, closeTo(90.77606923859237, eps));
      expect(r.totalLength, closeTo(5.3557880850769495, eps));
    });

    test('площадь и скорость', () {
      expect(r.area, closeTo(5.364329780958646, eps));
      expect(r.filtrationSpeed, closeTo(0.9320828890401407, eps));
      expect(r.areaRequired, closeTo(5, eps));
      expect(r.flowMax, closeTo(321.85978685751877, eps));
      expect(r.speedStatus, SpeedStatus.normal);
    });

    test('контроль', () {
      expect(r.pitchInner, closeTo(7.2134162166408355, eps));
      expect(r.pleatStatus, PleatStatus.ok);
      expect(r.errors, isEmpty);
    });
  });

  group('Конус_S (обратный режим)', () {
    final r = FilterCalculator.calculate(const CalcInputs(
      shape: FilterShape.cone,
      mode: CalcMode.byArea,
      height: 1000,
      dOutTop: 338,
      dOutBottom: 225,
      dInBottom: 135.47,
      targetArea: 5.39,
      thickness: 0.6,
      gap: 2,
      flow: 350,
      vTarget: 1.0,
      vMax: 1.3,
    ));

    test('геометрия и площадь', () {
      expect(r.pitchCalc, closeTo(14.91575134586142, eps));
      expect(r.pleatCount, 59);
      expect(r.area, closeTo(5.364329780958646, eps));
      expect(r.areaDeviation, closeTo(-0.004762563829564748, eps));
      expect(r.filtrationSpeed, closeTo(1.0874300372134975, eps));
      expect(r.areaRequired, closeTo(5.833333333333333, eps));
      expect(r.flowMax, closeTo(321.85978685751877, eps));
      expect(r.speedStatus, SpeedStatus.acceptable);
    });

    test('контроль', () {
      expect(r.pitchInner, closeTo(7.2134162166408355, eps));
      expect(r.pleatStatus, PleatStatus.ok);
      expect(r.errors, isEmpty);
    });
  });

  group('Защита от ошибок', () {
    test('d ≥ (D_out−D_in)/2 → ОШИБКА', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 400,
        dIn: 260,
        beta: 7,
        radialTolerance: 70,
      ));
      expect(r.errors, contains('ОШИБКА: d ≥ (D_out−D_in)/2'));
      expect(r.pleatHeight, isNull);
      expect(r.pleatCount, isNull);
    });

    test('h ≥ L → ОШИБКА', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 400,
        dIn: 260,
        beta: 7,
        capsHeight: 600,
      ));
      expect(r.errors, contains('ОШИБКА: h ≥ L'));
      expect(r.area, isNull);
    });

    test('целевая площадь недостижима → НЕДОСТИЖИМО', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byArea,
        height: 660,
        dOut: 350,
        dIn: 260,
        targetArea: 0.1,
      ));
      expect(r.errors,
          contains('НЕДОСТИЖИМО: увеличьте H или уменьшите A'));
      expect(r.pitchCalc, isNull);
    });

    test('конус: h ≥ L → ОШИБКА', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cone,
        mode: CalcMode.byBeta,
        height: 1000,
        dOutTop: 338,
        dOutBottom: 225,
        dInBottom: 135.47,
        beta: 3,
        capsHeight: 1000,
      ));
      expect(r.errors, contains('ОШИБКА: h ≥ L'));
    });

    test('складки сомкнуты у сердцевины → warning', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 400,
        dIn: 260,
        beta: 15,
        thickness: 0.6,
        gap: 2,
      ));
      expect(r.pitchInner, lessThan(r.pitchInnerMin!));
      expect(r.pleatStatus, PleatStatus.warning);
    });

    test('Q = 0 → скорость не считается', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 400,
        dIn: 260,
        beta: 7,
        flow: 0,
      ));
      expect(r.filtrationSpeed, isNull);
      expect(r.areaRequired, isNull);
      expect(r.flowMax, isNotNull);
      expect(r.speedStatus, SpeedStatus.none);
    });

    test('N = 0 (гигантский шаг) → НЕДОСТИЖИМО вместо #DIV/0! Excel', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 100,
        dIn: 20,
        beta: 0.05,
      ));
      expect(r.errors.any((e) => e.startsWith('НЕДОСТИЖИМО')), isTrue);
      expect(r.pleatCount, isNull);
      expect(r.pitchFact, isNull);
    });

    test('v_макс < v_цел → предупреждение, расчёт не блокируется', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 400,
        dIn: 260,
        beta: 7,
        flow: 500,
        vTarget: 1.3,
        vMax: 1.0,
      ));
      expect(r.warnings, isNotEmpty);
      expect(r.errors, isEmpty);
      expect(r.area, isNotNull);
    });

    test('нулевые размеры → ОШИБКА', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 0,
        dOut: 400,
        dIn: 260,
        beta: 7,
      ));
      expect(r.errors, contains('ОШИБКА: L ≤ 0'));
    });
  });
}
