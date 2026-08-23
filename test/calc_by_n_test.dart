import 'package:filter_calculator/engine/calculator.dart';
import 'package:flutter_test/flutter_test.dart';

/// Тесты третьего входа `CalcMode.byN` (issue #63, часть A — движок).
///
/// Эталонные входы скопированы из test/calculator_test.dart (Excel 4.11),
/// новых чисел не вводится: N для режима byN берётся из результата
/// существующего режима на тех же входах.
void main() {
  const eps = 1e-9;

  // --- Входы эталонов (копия test/calculator_test.dart) ---

  CalcInputs cylBeta(CalcMode mode, {int? n}) => CalcInputs(
        shape: FilterShape.cylinder,
        mode: mode,
        height: 600,
        dOut: 400,
        dIn: 260,
        beta: mode == CalcMode.byBeta ? 7 : null,
        pleatCount: n,
        thickness: 0.46,
        capsHeight: 35,
        kEff: 1,
        gap: 2,
        flow: 600,
        workMode: WorkMode.pulse,
        dustNorm: 1.0,
        dpAllowed: 150,
        permeability: 215,
        mediaDensity: 180,
        hMax: 70,
        constructionC: 135,
      );

  CalcInputs cylArea(CalcMode mode, {int? n}) => CalcInputs(
        shape: FilterShape.cylinder,
        mode: mode,
        height: 660,
        dOut: 350,
        dIn: 260,
        targetArea: mode == CalcMode.byArea ? 10 : null,
        pleatCount: n,
        thickness: 0.46,
        capsHeight: 35,
        kEff: 1,
        gap: 2,
        flow: 800,
        workMode: WorkMode.pulse,
        dustNorm: 1.0,
        dpAllowed: 150,
        permeability: 215,
        mediaDensity: 180,
        hMax: 70,
        constructionC: 135,
      );

  CalcInputs coneBeta(CalcMode mode, {int? n}) => CalcInputs(
        shape: FilterShape.cone,
        mode: mode,
        height: 1000,
        dOutTop: 338,
        dOutBottom: 225,
        dInBottom: 135.47,
        beta: mode == CalcMode.byBeta ? 3 : null,
        pleatCount: n,
        thickness: 0.9,
        capsHeight: 35,
        kEff: 1,
        gap: 2,
        flow: 300,
        workMode: WorkMode.static_,
        dpAllowed: 150,
        permeability: 107,
        mediaDensity: 135,
        hMax: 70,
        constructionC: 135,
      );

  CalcInputs coneArea(CalcMode mode, {int? n}) => CalcInputs(
        shape: FilterShape.cone,
        mode: mode,
        height: 1000,
        dOutTop: 338,
        dOutBottom: 225,
        dInBottom: 135.47,
        targetArea: mode == CalcMode.byArea ? 5.39 : null,
        pleatCount: n,
        thickness: 0.9,
        capsHeight: 35,
        kEff: 1,
        gap: 2,
        flow: 350,
        workMode: WorkMode.static_,
        dpAllowed: 150,
        permeability: 107,
        mediaDensity: 135,
        hMax: 70,
        constructionC: 135,
      );

  /// Все поля результата, которые не зависят от режима, обязаны совпасть
  /// между исходным режимом и byN (N взято из результата исходного режима).
  /// pitchCalc не сравнивается: в byBeta/byArea это входная величина шага,
  /// в byN — фактический шаг. areaDeviation не сравнивается: в byN его нет
  /// по построению (проверяется отдельным тестом).
  void expectParity(CalcResult base, CalcResult byN) {
    void numEq(double? a, double? b, String name) {
      if (a == null || b == null) {
        expect(a, b, reason: '$name: null-несовпадение');
      } else {
        expect(a, closeTo(b, eps), reason: name);
      }
    }

    expect(byN.pleatCount, base.pleatCount, reason: 'pleatCount');
    numEq(byN.pleatHeight, base.pleatHeight, 'pleatHeight');
    numEq(byN.workingLength, base.workingLength, 'workingLength');
    numEq(byN.pitchFact, base.pitchFact, 'pitchFact');
    numEq(byN.betaFact, base.betaFact, 'betaFact');
    numEq(byN.pleatLength, base.pleatLength, 'pleatLength');
    numEq(byN.totalLength, base.totalLength, 'totalLength');
    numEq(byN.area, base.area, 'area');
    numEq(byN.areaEff, base.areaEff, 'areaEff');
    numEq(byN.filtrationSpeed, base.filtrationSpeed, 'filtrationSpeed');
    numEq(byN.pressureDropMedia, base.pressureDropMedia, 'pressureDropMedia');
    numEq(byN.pressureDropConstruction, base.pressureDropConstruction,
        'pressureDropConstruction');
    numEq(byN.pressureDropTotal, base.pressureDropTotal, 'pressureDropTotal');
    numEq(byN.velocityAllowed, base.velocityAllowed, 'velocityAllowed');
    numEq(byN.areaRequired, base.areaRequired, 'areaRequired');
    numEq(byN.flowMax, base.flowMax, 'flowMax');
    numEq(byN.mediaMass, base.mediaMass, 'mediaMass');
    numEq(byN.pitchInner, base.pitchInner, 'pitchInner');
    numEq(byN.pitchInnerMin, base.pitchInnerMin, 'pitchInnerMin');
    expect(byN.pleatStatus, base.pleatStatus, reason: 'pleatStatus');
    expect(byN.pressureStatus, base.pressureStatus, reason: 'pressureStatus');
    expect(byN.velocityStatus, base.velocityStatus, reason: 'velocityStatus');
    expect(byN.hMaxStatus, base.hMaxStatus, reason: 'hMaxStatus');
    expect(byN.temperatureStatus, base.temperatureStatus,
        reason: 'temperatureStatus');
    expect(byN.chemStatus, base.chemStatus, reason: 'chemStatus');
    expect(byN.errors, base.errors, reason: 'errors');
  }

  group('паритет byN с исходным режимом', () {
    test('Цилиндр_β 4.11: byN(N из byBeta) == byBeta', () {
      final base = FilterCalculator.calculate(cylBeta(CalcMode.byBeta));
      expect(base.pleatCount, 125); // эталон, не новое число
      final byN = FilterCalculator.calculate(
          cylBeta(CalcMode.byN, n: base.pleatCount));
      expectParity(base, byN);
    });

    test('Цилиндр_S 4.11: byN(N из byArea) == byArea', () {
      final base = FilterCalculator.calculate(cylArea(CalcMode.byArea));
      expect(base.pleatCount, 177); // эталон, не новое число
      final byN = FilterCalculator.calculate(
          cylArea(CalcMode.byN, n: base.pleatCount));
      expectParity(base, byN);
    });

    test('Конус_β 4.11: byN(N из byBeta) == byBeta', () {
      final base = FilterCalculator.calculate(coneBeta(CalcMode.byBeta));
      expect(base.pleatCount, 59); // эталон, не новое число
      final byN = FilterCalculator.calculate(
          coneBeta(CalcMode.byN, n: base.pleatCount));
      expectParity(base, byN);
    });

    test('Конус_S 4.11: byN(N из byArea) == byArea', () {
      final base = FilterCalculator.calculate(coneArea(CalcMode.byArea));
      expect(base.pleatCount, 61); // эталон, не новое число
      final byN = FilterCalculator.calculate(
          coneArea(CalcMode.byN, n: base.pleatCount));
      expectParity(base, byN);
    });
  });

  group('особенности режима byN', () {
    test('pitchCalc == pitchFact (floor-ступени нет)', () {
      final baseInputs = [
        cylBeta(CalcMode.byBeta),
        cylArea(CalcMode.byArea),
        coneBeta(CalcMode.byBeta),
        coneArea(CalcMode.byArea),
      ];
      final makers = [cylBeta, cylArea, coneBeta, coneArea];
      for (var i = 0; i < baseInputs.length; i++) {
        final base = FilterCalculator.calculate(baseInputs[i]);
        final byN = FilterCalculator.calculate(
            makers[i](CalcMode.byN, n: base.pleatCount));
        expect(byN.pitchCalc, isNotNull);
        expect(byN.pitchCalc, closeTo(byN.pitchFact!, eps));
      }
    });

    test('areaDeviation == null в byN', () {
      final base = FilterCalculator.calculate(cylArea(CalcMode.byArea));
      expect(base.areaDeviation, isNotNull); // в byArea отклонение есть
      final byN = FilterCalculator.calculate(
          cylArea(CalcMode.byN, n: base.pleatCount));
      expect(byN.areaDeviation, isNull);
    });

    test('N = 0 → существующий текст ошибки, расчёт не падает', () {
      final r = FilterCalculator.calculate(cylBeta(CalcMode.byN, n: 0));
      expect(
          r.errors,
          contains(
              'НЕДОСТИЖИМО: меньше одной гофры на окружности — увеличьте β/площадь или диаметр'));
      expect(r.pleatCount, isNull);
      expect(r.area, isNull);
    });

    test('N = -1 → существующий текст ошибки, расчёт не падает', () {
      final r = FilterCalculator.calculate(cylBeta(CalcMode.byN, n: -1));
      expect(
          r.errors,
          contains(
              'НЕДОСТИЖИМО: меньше одной гофры на окружности — увеличьте β/площадь или диаметр'));
      expect(r.pleatCount, isNull);
    });
  });

  test('floor-устойчивость: N от 20 до 600 возвращается ровно', () {
    // Геометрия эталона Цилиндр_β (H=600, D_out=400, D_in=260).
    for (var n = 20; n <= 600; n++) {
      final r = FilterCalculator.calculate(cylBeta(CalcMode.byN, n: n));
      expect(r.pleatCount, n, reason: 'N=$n: floor съёл единицу');
    }
  });
}
