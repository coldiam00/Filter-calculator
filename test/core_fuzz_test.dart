/// Фаззинг ядра (#104): FilterCalculator.calculate не бросает НИКОГДА —
/// ни на одном из ≥100 000 наборов полного спектра входов, включая
/// NaN, ±Infinity, 1e±308, отрицательные и нулевые значения.
///
/// Контракт ядра: при непригодных входах возвращается CalcResult
/// с непустым errors; при нефинитном входе — ещё и без чисел.
///
/// Генератор с фиксированным seed (104): падение воспроизводимо.
/// При броске тест печатает входной набор целиком.
library;

import 'dart:math' as math;

import 'package:filter_calculator/engine/calculator.dart';
import 'package:flutter_test/flutter_test.dart';

/// Спектр double: нули, отрицательные, денормали, обычные, огромные,
/// нефинитные. «Красивых» значений намеренно мало.
const _specials = [
  0.0, -0.0, 1e-320, 5e-324, 0.001, -1.0, 1.0, 35.0, 400.0, 999999.999,
  1e6, 1e12, 1e100, 1e308, -1e308, double.maxFinite,
  double.infinity, double.negativeInfinity, double.nan,
];

double _pickDouble(math.Random r) {
  if (r.nextInt(4) == 0) return _specials[r.nextInt(_specials.length)];
  // Случайная величина по лог-шкале (1e-12 … 1e12) со случайным знаком.
  final mag = math.pow(10.0, r.nextDouble() * 24 - 12).toDouble();
  return r.nextBool() ? mag : -mag;
}

double? _pickNullableDouble(math.Random r) =>
    r.nextInt(6) == 0 ? null : _pickDouble(r);

/// pleatCount: 0 и 1 обязаны быть в спектре (issue #104), как и
/// выход за UI-предел 9999.
int? _pickInt(math.Random r) {
  if (r.nextInt(6) == 0) return null;
  const specials = [0, 1, -1, 2, 9999, 1000000, 2147483647];
  if (r.nextInt(2) == 0) return specials[r.nextInt(specials.length)];
  return r.nextInt(10000);
}

CalcInputs _randomInputs(math.Random r) => CalcInputs(
      shape: FilterShape.values[r.nextInt(FilterShape.values.length)],
      mode: CalcMode.values[r.nextInt(CalcMode.values.length)],
      height: _pickDouble(r),
      dOut: _pickNullableDouble(r),
      dIn: _pickNullableDouble(r),
      dOutTop: _pickNullableDouble(r),
      dOutBottom: _pickNullableDouble(r),
      dInBottom: _pickNullableDouble(r),
      beta: _pickNullableDouble(r),
      targetArea: _pickNullableDouble(r),
      pleatCount: _pickInt(r),
      thickness: _pickDouble(r),
      capsHeight: _pickDouble(r),
      kEff: _pickDouble(r),
      gap: _pickDouble(r),
      flow: _pickDouble(r),
      workMode: WorkMode.values[r.nextInt(WorkMode.values.length)],
      dustNorm: _pickNullableDouble(r),
      dpAllowed: _pickDouble(r),
      gasTemperature: _pickNullableDouble(r),
      aggressive: r.nextBool(),
      permeability: _pickNullableDouble(r),
      mediaDensity: _pickNullableDouble(r),
      hMax: _pickNullableDouble(r),
      tMax: _pickNullableDouble(r),
      chemResistant: r.nextBool() ? null : r.nextBool(),
      constructionC: _pickDouble(r),
    );

String _describe(CalcInputs i) => 'CalcInputs('
    'shape: ${i.shape}, mode: ${i.mode}, height: ${i.height}, '
    'dOut: ${i.dOut}, dIn: ${i.dIn}, dOutTop: ${i.dOutTop}, '
    'dOutBottom: ${i.dOutBottom}, dInBottom: ${i.dInBottom}, '
    'beta: ${i.beta}, targetArea: ${i.targetArea}, '
    'pleatCount: ${i.pleatCount}, thickness: ${i.thickness}, '
    'capsHeight: ${i.capsHeight}, kEff: ${i.kEff}, gap: ${i.gap}, '
    'flow: ${i.flow}, workMode: ${i.workMode}, dustNorm: ${i.dustNorm}, '
    'dpAllowed: ${i.dpAllowed}, gasTemperature: ${i.gasTemperature}, '
    'aggressive: ${i.aggressive}, permeability: ${i.permeability}, '
    'mediaDensity: ${i.mediaDensity}, hMax: ${i.hMax}, tMax: ${i.tMax}, '
    'chemResistant: ${i.chemResistant}, constructionC: ${i.constructionC})';

/// Все числовые поля результата (для контракта «ошибка → без чисел»).
List<double?> _numericFields(CalcResult r) => [
      r.pleatHeight, r.workingLength, r.coneSlant, r.dEff, r.pitchCalc,
      r.pitchFact, r.betaFact, r.pleatLength, r.totalLength, r.area,
      r.areaDeviation, r.areaEff, r.filtrationSpeed, r.velocityAllowed,
      r.pressureDropMedia, r.pressureDropConstruction, r.pressureDropTotal,
      r.areaRequired, r.flowMax, r.mediaMass, r.pitchInner, r.pitchInnerMin,
    ];

void main() {
  test('фаззинг: 150 000 наборов полного спектра — calculate не бросает',
      () {
    const total = 150000;
    final r = math.Random(104); // фиксированный seed — воспроизводимо
    for (var k = 0; k < total; k++) {
      final i = _randomInputs(r);
      CalcResult? res;
      try {
        res = FilterCalculator.calculate(i);
      } catch (e) {
        fail('Бросок на наборе #${k + 1}: ${e.runtimeType}: $e\n'
            'ВХОД: ${_describe(i)}');
      }
      // Нефинитный вход → понятная ошибка и ни одного числа в результате.
      final inputsFinite = [
        i.height, i.dOut, i.dIn, i.dOutTop, i.dOutBottom, i.dInBottom,
        i.beta, i.targetArea, i.thickness, i.capsHeight, i.kEff, i.gap,
        i.flow, i.dustNorm, i.dpAllowed, i.gasTemperature, i.permeability,
        i.mediaDensity, i.hMax, i.tMax, i.constructionC,
      ].every((v) => v == null || v.isFinite);
      if (!inputsFinite) {
        if (res.errors.isEmpty) {
          fail('Нефинитный вход без ошибки в результате\n'
              'ВХОД: ${_describe(i)}');
        }
        final leaked =
            _numericFields(res).where((v) => v != null).toList();
        if (leaked.isNotEmpty || res.pleatCount != null) {
          fail('Нефинитный вход, но в результате числа: $leaked, '
              'N=${res.pleatCount}\nВХОД: ${_describe(i)}');
        }
      }
    }
  });

  group('граничные случаи из задания #104', () {
    CalcResult run(CalcInputs i) => FilterCalculator.calculate(i);

    test('D_in > D_out — ошибка, не бросок', () {
      final r = run(const CalcInputs(
          shape: FilterShape.cylinder,
          mode: CalcMode.byBeta,
          height: 600,
          dOut: 260,
          dIn: 400,
          beta: 7));
      expect(r.errors, isNotEmpty);
    });

    test('h ≥ L — ошибка, не бросок', () {
      final r = run(const CalcInputs(
          shape: FilterShape.cylinder,
          mode: CalcMode.byBeta,
          height: 30,
          dOut: 400,
          dIn: 260,
          beta: 7,
          capsHeight: 35));
      expect(r.errors, isNotEmpty);
    });

    test('нулевые толщина и зазор — считается без броска', () {
      final r = run(const CalcInputs(
          shape: FilterShape.cylinder,
          mode: CalcMode.byBeta,
          height: 600,
          dOut: 400,
          dIn: 260,
          beta: 7,
          thickness: 0,
          gap: 0));
      expect(r.pleatCount, isNotNull);
    });

    test('β близкое к нулю — недостижимо как ошибка, не бросок', () {
      final r = run(const CalcInputs(
          shape: FilterShape.cylinder,
          mode: CalcMode.byBeta,
          height: 600,
          dOut: 400,
          dIn: 260,
          beta: 1e-12));
      // W = H/β огромен → гофр меньше одной → ошибка, не исключение.
      expect(r.errors, isNotEmpty);
    });

    test('β огромное (1e308) — шаг ≈ 0: ошибка, не UnsupportedError', () {
      // До правки #104: UnsupportedError от floor() на нефинитном частном.
      final r = run(const CalcInputs(
          shape: FilterShape.cylinder,
          mode: CalcMode.byBeta,
          height: 600,
          dOut: 400,
          dIn: 260,
          beta: 1e308));
      expect(r.errors, isNotEmpty);
    });

    test('целевая площадь в тысячи м² — считается без броска', () {
      final r = run(const CalcInputs(
          shape: FilterShape.cylinder,
          mode: CalcMode.byArea,
          height: 600,
          dOut: 400,
          dIn: 260,
          targetArea: 5000));
      expect(r.errors, isEmpty);
      expect(r.area, isNotNull);
    });

    test('целевая площадь 1e308 — ошибка, не бросок', () {
      // До правки #104: k = A·10⁶/(…) переполняется → floor() бросает.
      final r = run(const CalcInputs(
          shape: FilterShape.cylinder,
          mode: CalcMode.byArea,
          height: 600,
          dOut: 400,
          dIn: 260,
          targetArea: 1e308));
      expect(r.errors, isNotEmpty);
    });

    test('pleatCount = 0 — ошибка, не бросок', () {
      final r = run(const CalcInputs(
          shape: FilterShape.cylinder,
          mode: CalcMode.byN,
          height: 600,
          dOut: 400,
          dIn: 260,
          pleatCount: 0));
      expect(r.errors, isNotEmpty);
    });

    test('pleatCount = 1 — считается без броска', () {
      final r = run(const CalcInputs(
          shape: FilterShape.cylinder,
          mode: CalcMode.byN,
          height: 600,
          dOut: 400,
          dIn: 260,
          pleatCount: 1));
      expect(r.errors, isEmpty);
      expect(r.pleatCount, 1);
    });

    test('диаметр из JSON «1e999» (Infinity) — ошибка без чисел', () {
      // Путь из прода (#104): cards.json с «1e999» — jsonDecode даёт
      // Infinity, это валидный JSON; до правки — UnsupportedError.
      final r = run(const CalcInputs(
          shape: FilterShape.cylinder,
          mode: CalcMode.byBeta,
          height: 600,
          dOut: double.infinity,
          dIn: 260,
          beta: 7));
      expect(r.errors, isNotEmpty);
      expect(r.pleatCount, isNull);
      expect(_numericFields(r).every((v) => v == null), isTrue);
    });

    test('NaN во входе — ошибка без чисел', () {
      final r = run(const CalcInputs(
          shape: FilterShape.cone,
          mode: CalcMode.byBeta,
          height: double.nan,
          dOutTop: 338,
          dOutBottom: 225,
          dInBottom: 135,
          beta: 3));
      expect(r.errors, isNotEmpty);
      expect(r.pleatCount, isNull);
      expect(_numericFields(r).every((v) => v == null), isTrue);
    });
  });
}
