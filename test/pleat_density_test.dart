import 'dart:math' as math;

import 'package:filter_calculator/engine/calculator.dart';
import 'package:flutter_test/flutter_test.dart';

/// Тесты четвёртого входа `CalcMode.byDensity` — плотность гофр на
/// 10 см (issue #94, движок).
///
/// Эталонные входы скопированы из test/calc_by_n_test.dart (Excel 4.11),
/// новых чисел не вводится: N и плотность выводятся из результата
/// существующих режимов на тех же входах.
void main() {
  const eps = 1e-9;

  // --- Входы эталонов (копия test/calc_by_n_test.dart) ---

  CalcInputs cylBeta(CalcMode mode, {int? n, double? density}) => CalcInputs(
        shape: FilterShape.cylinder,
        mode: mode,
        height: 600,
        dOut: 400,
        dIn: 260,
        beta: mode == CalcMode.byBeta ? 7 : null,
        pleatCount: n,
        pleatDensity: density,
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

  CalcInputs coneBeta(CalcMode mode, {int? n, double? density}) => CalcInputs(
        shape: FilterShape.cone,
        mode: mode,
        height: 1000,
        dOutTop: 338,
        dOutBottom: 225,
        dInBottom: 135.47,
        beta: mode == CalcMode.byBeta ? 3 : null,
        pleatCount: n,
        pleatDensity: density,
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

  /// Все поля результата, не зависящие от режима, обязаны совпасть
  /// (как в calc_by_n_test, плюс новые поля #94). pitchCalc и
  /// areaDeviation не сравниваются — как в #63.
  void expectParity(CalcResult base, CalcResult byDensity) {
    void numEq(double? a, double? b, String name) {
      if (a == null || b == null) {
        expect(a, b, reason: '$name: null-несовпадение');
      } else {
        expect(a, closeTo(b, eps), reason: name);
      }
    }

    expect(byDensity.pleatCount, base.pleatCount, reason: 'pleatCount');
    numEq(byDensity.pleatHeight, base.pleatHeight, 'pleatHeight');
    numEq(byDensity.workingLength, base.workingLength, 'workingLength');
    numEq(byDensity.pitchFact, base.pitchFact, 'pitchFact');
    numEq(byDensity.betaFact, base.betaFact, 'betaFact');
    numEq(byDensity.pleatLength, base.pleatLength, 'pleatLength');
    numEq(byDensity.totalLength, base.totalLength, 'totalLength');
    numEq(byDensity.area, base.area, 'area');
    numEq(byDensity.areaEff, base.areaEff, 'areaEff');
    numEq(byDensity.filtrationSpeed, base.filtrationSpeed, 'filtrationSpeed');
    numEq(byDensity.pressureDropMedia, base.pressureDropMedia,
        'pressureDropMedia');
    numEq(byDensity.pressureDropConstruction, base.pressureDropConstruction,
        'pressureDropConstruction');
    numEq(byDensity.pressureDropTotal, base.pressureDropTotal,
        'pressureDropTotal');
    numEq(byDensity.velocityAllowed, base.velocityAllowed, 'velocityAllowed');
    numEq(byDensity.areaRequired, base.areaRequired, 'areaRequired');
    numEq(byDensity.flowMax, base.flowMax, 'flowMax');
    numEq(byDensity.mediaMass, base.mediaMass, 'mediaMass');
    numEq(byDensity.pitchInner, base.pitchInner, 'pitchInner');
    numEq(byDensity.pitchInnerMin, base.pitchInnerMin, 'pitchInnerMin');
    numEq(byDensity.pleatDensityFact, base.pleatDensityFact,
        'pleatDensityFact');
    numEq(byDensity.densityRefDiameter, base.densityRefDiameter,
        'densityRefDiameter');
    expect(byDensity.pleatStatus, base.pleatStatus, reason: 'pleatStatus');
    expect(byDensity.pressureStatus, base.pressureStatus,
        reason: 'pressureStatus');
    expect(byDensity.velocityStatus, base.velocityStatus,
        reason: 'velocityStatus');
    expect(byDensity.hMaxStatus, base.hMaxStatus, reason: 'hMaxStatus');
    expect(byDensity.temperatureStatus, base.temperatureStatus,
        reason: 'temperatureStatus');
    expect(byDensity.chemStatus, base.chemStatus, reason: 'chemStatus');
    expect(byDensity.errors, base.errors, reason: 'errors');
  }

  group('паритет byDensity с исходным режимом (#94)', () {
    test('Цилиндр_β 4.11: byDensity(плотность из N) == byBeta', () {
      final base = FilterCalculator.calculate(cylBeta(CalcMode.byBeta));
      expect(base.pleatCount, 125); // эталон, не новое число
      // Плотность вычисляется из N и опорного диаметра — не новое число.
      final density =
          base.pleatCount! * 100 / (math.pi * base.densityRefDiameter!);
      final byDensity = FilterCalculator.calculate(
          cylBeta(CalcMode.byDensity, density: density));
      expect(byDensity.pleatCount, 125);
      expectParity(base, byDensity);
    });

    test('Конус_β 4.11: byDensity(плотность из N) == byBeta', () {
      final base = FilterCalculator.calculate(coneBeta(CalcMode.byBeta));
      expect(base.pleatCount, 59); // эталон, не новое число
      final density =
          base.pleatCount! * 100 / (math.pi * base.densityRefDiameter!);
      final byDensity = FilterCalculator.calculate(
          coneBeta(CalcMode.byDensity, density: density));
      expect(byDensity.pleatCount, 59);
      expectParity(base, byDensity);
    });
  });

  group('устойчивость плотности (#94): round(плотность_факт(N)…) == N', () {
    // Дрейфа нет по построению (плотность_факт попадает в центр интервала
    // округления) — проверяем на всём рабочем диапазоне N, включая
    // округление плотности до 3 знаков (формат вывода в поле).
    for (final shape in [FilterShape.cylinder, FilterShape.cone]) {
      test('$shape: N от 20 до 600 возвращается ровно', () {
        for (var n = 20; n <= 600; n++) {
          final byN = FilterCalculator.calculate(shape == FilterShape.cylinder
              ? cylBeta(CalcMode.byN, n: n)
              : coneBeta(CalcMode.byN, n: n));
          expect(byN.errors, isEmpty, reason: 'N=$n');
          final fact = byN.pleatDensityFact!;
          // 1) сырой round-trip через движок;
          final back = FilterCalculator.calculate(
              shape == FilterShape.cylinder
                  ? cylBeta(CalcMode.byDensity, density: fact)
                  : coneBeta(CalcMode.byDensity, density: fact));
          expect(back.pleatCount, n, reason: 'сырой round-trip, N=$n');
          // 2) после округления плотности до 3 знаков (вывод в поле).
          final shown = double.parse(fact.toStringAsFixed(3));
          final backShown = FilterCalculator.calculate(
              shape == FilterShape.cylinder
                  ? cylBeta(CalcMode.byDensity, density: shown)
                  : coneBeta(CalcMode.byDensity, density: shown));
          expect(backShown.pleatCount, n, reason: '3 знака, N=$n');
        }
      });
    }
  });

  group('опора замера плотности (#94)', () {
    test('конус: densityRefDiameter == D_низ, не D_eff', () {
      final r = FilterCalculator.calculate(coneBeta(CalcMode.byBeta));
      expect(r.densityRefDiameter, 225); // нижняя крышка
      expect(r.densityRefDiameter, isNot(r.dEff)); // не 281.5
      // На эталоне: 8.35 шт/10 см у нижней крышки против 6.67 по D_eff.
      expect(r.pleatDensityFact!, closeTo(8.35, 0.01));
      expect(r.pleatDensityFact!, isNot(closeTo(6.67, 0.01)));
    });

    test('цилиндр: densityRefDiameter == D_out', () {
      final r = FilterCalculator.calculate(cylBeta(CalcMode.byBeta));
      expect(r.densityRefDiameter, 400);
    });

    test('pleatDensityFact и densityRefDiameter заполнены в byBeta/byArea',
        () {
      for (final r in [
        FilterCalculator.calculate(cylBeta(CalcMode.byBeta)),
        FilterCalculator.calculate(coneBeta(CalcMode.byBeta)),
      ]) {
        expect(r.pleatDensityFact, isNotNull);
        expect(r.densityRefDiameter, isNotNull);
      }
    });
  });

  group('краевые случаи (#94)', () {
    test('округление к ближайшему, не вниз: 59.6 гофры → N = 60', () {
      // floor дал бы 59; плотность — оценка N, округляем к ближайшему.
      final density = 59.6 * 100 / (math.pi * 225);
      final r = FilterCalculator.calculate(
          coneBeta(CalcMode.byDensity, density: density));
      expect(r.errors, isEmpty);
      expect(r.pleatCount, 60);
    });

    test('плотность даёт N < 1 → существующий текст НЕДОСТИЖИМО', () {
      final r = FilterCalculator.calculate(
          cylBeta(CalcMode.byDensity, density: 0.01));
      expect(
          r.errors,
          contains('НЕДОСТИЖИМО: меньше одной гофры на окружности — '
              'увеличьте β/площадь или диаметр'));
    });

    test('гигантская плотность (nd > 2^53) → понятная ошибка, не мусор',
        () {
      final r = FilterCalculator.calculate(
          cylBeta(CalcMode.byDensity, density: 1e15));
      expect(
          r.errors,
          contains('НЕДОСТИЖИМО: шаг гофры вне диапазона конечных чисел — '
              'уменьшите β/площадь или измените диаметры'));
    });

    test('нефинитная плотность (JSON 1e999) → ОШИБКА без чисел (#104)',
        () {
      final r = FilterCalculator.calculate(
          cylBeta(CalcMode.byDensity, density: double.infinity));
      expect(r.errors,
          contains('ОШИБКА: значение вне диапазона конечных чисел'));
    });
  });
}
