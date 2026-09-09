import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/share/velocity_limit_text.dart';
import 'package:flutter_test/flutter_test.dart';

/// Причина ограничения v_доп (#117, шаг 4): три кандидата — ΔP₀, норма пыли,
/// потолок скорости — и какой из них сработал. Плюс измеренные умолчания
/// k_eff = 0.9 и C = 12 (шаг 2).
void main() {
  const eps = 1e-9;

  // По умолчанию C = 12: byPressure(150 Па, P=215) ≈ 5.45 — выше потолка 1.2,
  // поэтому по умолчанию решает норма пыли или потолок, а не ΔP₀.
  CalcResult calc({
    WorkMode mode = WorkMode.pulse,
    double? dustNorm = 1.0,
    double dpAllowed = 150,
    double ceiling = 1.2,
  }) =>
      FilterCalculator.calculate(CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 400,
        dIn: 260,
        beta: 7,
        flow: 600,
        workMode: mode,
        dustNorm: dustNorm,
        dpAllowed: dpAllowed,
        permeability: 215,
        velocityCeiling: ceiling,
      ));

  group('умолчания применяются парой (#117, шаг 2)', () {
    test('k_eff = 0.9 и C = 12 — одна пара из одного замера', () {
      expect(kDefaultKEff, 0.9);
      expect(kDefaultConstructionC, 12.0);
    });

    test('CalcInputs без явных значений берёт пару + потолок 1.2', () {
      const i = CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 400,
        dIn: 260,
        beta: 7,
      );
      expect(i.kEff, kDefaultKEff);
      expect(i.constructionC, kDefaultConstructionC);
      expect(i.velocityCeiling, kDefaultVelocityCeiling);
    });
  });

  group('причина ограничения v_доп (#117, шаг 4)', () {
    test('норма пыли ниже → dustNorm', () {
      final r = calc(dustNorm: 0.5);
      expect(r.velocityAllowed, closeTo(0.5, eps));
      expect(r.velocityLimit, VelocityLimit.dustNorm);
    });

    test('ΔP₀ ниже (малый допуск) → pressure', () {
      // C=12: byPressure = 25/(200000/(60·215)+12) ≈ 0.909 < 1.0.
      final r = calc(dpAllowed: 25);
      expect(r.velocityAllowed, closeTo(0.9089627959413754, eps));
      expect(r.velocityLimit, VelocityLimit.pressure);
    });

    test('потолок ниже → ceiling', () {
      final r = calc(ceiling: 0.8);
      expect(r.velocityAllowed, closeTo(0.8, eps));
      expect(r.velocityLimit, VelocityLimit.ceiling);
    });

    test('статика: норма не применяется, решает min(ΔP₀, потолок)', () {
      final r = calc(mode: WorkMode.static_, dustNorm: 0.5);
      expect(r.velocityByDustNorm, isNull);
      expect(r.velocityAllowed, closeTo(1.2, eps)); // byPressure 5.45 > 1.2
      expect(r.velocityLimit, VelocityLimit.ceiling);
    });

    test('потолок 0.8, пыль не выбрана → решает потолок', () {
      final r = calc(ceiling: 0.8, dustNorm: null);
      expect(r.velocityAllowed, closeTo(0.8, eps));
      expect(r.velocityLimit, VelocityLimit.ceiling);
    });

    test('потолок 1.5, пыль не выбрана → решает запасная норма 1.2', () {
      final r = calc(ceiling: 1.5, dustNorm: null);
      expect(r.velocityAllowed, closeTo(1.2, eps));
      expect(r.velocityLimit, VelocityLimit.dustNorm);
    });

    test('равенство запасной нормы и потолка (1.2 = 1.2) → потолок, норма видна',
        () {
      // Свежая установка: пыль не выбрана → запасная норма 1.2, потолок 1.2.
      // Это самое обычное равенство, а не экзотика. Приоритет закреплён:
      // потолок > норма > ΔP₀ (перестановка веток ломает этот тест).
      final r = calc(dustNorm: null);
      expect(r.velocityAllowed, closeTo(1.2, eps));
      expect(r.velocityLimit, VelocityLimit.ceiling);
      final t = velocityLimitExplanation(r)!;
      expect(t.reason, 'упёрлось в предельную нагрузку');
      expect(t.others, contains('по норме для этой пыли 1.20'));
    });
  });

  group('текст «чем ограничено» (#117, шаг 4)', () {
    test('предельная нагрузка + две несработавшие величины', () {
      final r = calc(ceiling: 0.8, dustNorm: 0.9);
      final t = velocityLimitExplanation(r)!;
      expect(t.reason, 'упёрлось в предельную нагрузку');
      expect(t.others, contains('по ΔP₀ было бы 5.45'));
      expect(t.others, contains('по норме для этой пыли 0.90'));
    });

    test('статика: норма показана как неприменимая, а не числом', () {
      final r = calc(mode: WorkMode.static_, dustNorm: 0.5, ceiling: 0.8);
      final t = velocityLimitExplanation(r)!;
      expect(t.reason, 'упёрлось в предельную нагрузку');
      expect(t.others, contains('норма по пыли не применяется'));
      expect(t.others, isNot(contains('по норме для этой пыли')));
    });

    test('норма пыли — причина, потолок и ΔP₀ в пояснении', () {
      final r = calc(dustNorm: 0.5);
      final t = velocityLimitExplanation(r)!;
      expect(t.reason, 'упёрлось в норму по типу пыли');
      expect(t.others, contains('по ΔP₀ было бы 5.45'));
      expect(t.others, contains('по предельной нагрузке 1.20'));
    });

    test('скорость не посчитана (P не задан) → объяснение отсутствует', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 400,
        dIn: 260,
        beta: 7,
        flow: 600,
      ));
      expect(r.velocityAllowed, isNull);
      expect(velocityLimitExplanation(r), isNull);
    });
  });
}
