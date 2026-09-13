import 'package:filter_calculator/data/cartridge_size.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:flutter_test/flutter_test.dart';

/// #119, часть 2, долг A1: `minCurvatureRadius` молча предполагает A ≥ B.
///
/// Лечение из двух шагов: (1) симметричный ρ_min = (меньшая полуось)²/большая,
/// побитно прежний при a ≥ b; (2) валидация `bOut > aOut` и в `calculate`, и в
/// `validateCartridgeSize`.
void main() {
  group('minCurvatureRadius симметричен и побитно стабилен', () {
    test('при a ≥ b — побитно прежнее b*b/a', () {
      final pairs = [
        (182.5, 144.5), // эталон DFO
        (200.0, 100.0),
        (144.5, 144.5), // вырожденный (a == b)
        (289.0, 289.0),
        (1e-3, 1e-4),
        (1e3, 1e-3),
        (0.5, 0.5),
      ];
      for (final (a, b) in pairs) {
        expect(
          FilterCalculator.minCurvatureRadius(a, b),
          b * b / a,
          reason: 'a=$a, b=$b: при a ≥ b обязано быть побитно b*b/a',
        );
      }
    });

    test('симметричен: ρ_min(a, b) == ρ_min(b, a)', () {
      expect(
        FilterCalculator.minCurvatureRadius(182.5, 144.5),
        FilterCalculator.minCurvatureRadius(144.5, 182.5),
      );
      expect(
        FilterCalculator.minCurvatureRadius(200.0, 100.0),
        FilterCalculator.minCurvatureRadius(100.0, 200.0),
      );
    });
  });

  group('валидация переставленных осей', () {
    CalcInputs oval({double aOut = 365, double bOut = 289, double aIn = 288.8,
        double bIn = 212.8}) =>
        CalcInputs(
          shape: FilterShape.oval,
          mode: CalcMode.byBeta,
          height: 660,
          capsHeight: 26,
          aOut: aOut,
          bOut: bOut,
          aIn: aIn,
          bIn: bIn,
          beta: 7,
        );

    test('bOut > aOut даёт ошибку с внятным текстом', () {
      final r = FilterCalculator.calculate(oval(aOut: 289, bOut: 365));
      expect(
        r.errors,
        contains(
            'ОШИБКА: B больше A — A это большая ось, B малая; '
            'похоже, размеры переставлены местами'),
      );
      // Расчёт прерван до геометрии: периметры не посчитаны.
      expect(r.perimeterOuter, isNull);
    });

    test('aOut == bOut (вырожденный) ошибки не даёт', () {
      final r = FilterCalculator.calculate(
          oval(aOut: 289, bOut: 289, aIn: 260, bIn: 260));
      expect(r.errors, isEmpty);
      expect(r.perimeterOuter, isNotNull);
    });

    test('валидация типоразмера ловит то же', () {
      final s = CartridgeSize(
        name: 'Переставлено',
        shape: FilterShape.oval,
        height: 660,
        capsHeight: 26,
        aOut: 289,
        bOut: 365,
        aIn: 212.8,
        bIn: 288.8,
      );
      expect(
        validateCartridgeSize(s, nameTaken: (_) => false),
        contains('B должен быть меньше A — A это большая ось, B малая; '
            'похоже, размеры переставлены местами'),
      );
    });
  });
}
