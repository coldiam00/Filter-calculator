import 'dart:math' as math;

import 'package:filter_calculator/engine/calculator.dart';
import 'package:flutter_test/flutter_test.dart';

/// #119, часть 2, долг A2 + раздел B: новые поля [CalcResult.perimeterOuter] /
/// [perimeterInner] / [curvatureRadiusMin] наблюдаемы на выходе `calculate()`.
///
/// P_in проверяется ЧЕРЕЗ `calculate()` (боевой путь), а не прямым вызовом
/// `steinerInnerPerimeter` — мутация Штейнера внутри ядра должна покраснеть.
void main() {
  group('периметры цилиндра и конуса — побитно π·D, ρ_min = null', () {
    test('цилиндр: P_out = π·D_out, P_in = π·D_in', () {
      final dOuts = [400.0, 289.0, 100.0, 1e3, 0.5];
      for (final dOut in dOuts) {
        final dIn = dOut * 0.7;
        final r = FilterCalculator.calculate(CalcInputs(
          shape: FilterShape.cylinder,
          mode: CalcMode.byBeta,
          height: 600,
          capsHeight: 30,
          dOut: dOut,
          dIn: dIn,
          beta: 7,
        ));
        expect(r.perimeterOuter, math.pi * dOut,
            reason: 'P_out обязано быть побитно π·D_out (dOut=$dOut)');
        expect(r.perimeterInner, math.pi * dIn,
            reason: 'P_in обязано быть побитно π·D_in (dIn=$dIn)');
        expect(r.curvatureRadiusMin, isNull);
      }
    });

    test('конус: P_out = π·D_eff, P_in = π·D_in_низ', () {
      final cases = [
        (400.0, 200.0, 180.0),
        (289.0, 289.0, 260.0),
        (350.0, 300.0, 250.0),
        (1e3, 500.0, 400.0),
      ];
      for (final (dTop, dBottom, dInB) in cases) {
        final r = FilterCalculator.calculate(CalcInputs(
          shape: FilterShape.cone,
          mode: CalcMode.byBeta,
          height: 660,
          capsHeight: 30,
          dOutTop: dTop,
          dOutBottom: dBottom,
          dInBottom: dInB,
          beta: 7,
        ));
        expect(r.perimeterOuter, math.pi * r.dEff!,
            reason: 'P_out обязано быть побитно π·D_eff ($dTop/$dBottom)');
        expect(r.perimeterInner, math.pi * dInB,
            reason: 'P_in обязано быть побитно π·D_in_низ ($dInB)');
        expect(r.curvatureRadiusMin, isNull);
      }
    });
  });

  group('овал: периметры и ρ_min через calculate()', () {
    CalcInputs dfo({double? pOutMeasured}) => CalcInputs(
          shape: FilterShape.oval,
          mode: CalcMode.byBeta,
          height: 660,
          capsHeight: 26,
          aOut: 365,
          bOut: 289,
          aIn: 288.8,
          bIn: 212.8,
          beta: 7,
          pOutMeasured: pOutMeasured,
        );

    test('эталон DFO: P_out / P_in / ρ_min', () {
      final r = FilterCalculator.calculate(dfo());
      expect(r.perimeterOuter, closeTo(1030.7720, 5e-4));
      expect(r.perimeterInner, closeTo(791.3826, 5e-4));
      expect(r.curvatureRadiusMin, closeTo(114.412, 5e-4));
    });

    test('P_in = P_out − 2πH побитно (Штейнер, не что-то похожее)', () {
      final r = FilterCalculator.calculate(dfo());
      expect(
        r.perimeterInner,
        r.perimeterOuter! - 2 * math.pi * r.pleatHeight!,
        reason: 'P_in обязано быть побитно P_out − 2πH',
      );
    });

    test('измеренный P_out перекрывает Раманужана и входит в Штейнер', () {
      final r = FilterCalculator.calculate(dfo(pOutMeasured: 1100.0));
      expect(r.perimeterOuter, 1100.0);
      expect(r.perimeterInner, 1100.0 - 2 * math.pi * r.pleatHeight!);
    });
  });
}
