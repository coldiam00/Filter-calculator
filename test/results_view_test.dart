import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/results_view.dart';
import 'package:flutter_test/flutter_test.dart';

/// Тесты UI результатов 2.0 (#25): чистая логика герой-блока,
/// шкалы скорости и агрегации статусов чипов.
void main() {
  /// Реальный расчёт эталонной геометрии Цилиндр_β (#21) с М704.
  CalcResult byBetaResult() => FilterCalculator.calculate(const CalcInputs(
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

  group('герой-блок', () {
    test('прямой режим: A / v / N', () {
      final r = byBetaResult();
      final m = heroMetrics(r, mode: CalcMode.byBeta);
      expect(m.map((e) => e.label), ['A', 'v', 'N']);
      expect(m.map((e) => e.unit), ['м²', 'м/мин', 'шт']);
      expect(m[0].value, fmt(r.area, 3));
      expect(m[1].value, fmt(r.filtrationSpeed));
      expect(m[2].value, r.pleatCount.toString());
    });

    test('обратный режим: A_факт / v / отклонение от цели', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byArea,
        height: 600,
        dOut: 400,
        dIn: 260,
        targetArea: 10,
        capsHeight: 35,
        gap: 2,
        flow: 600,
        thickness: 0.46,
        permeability: 215,
      ));
      final m = heroMetrics(r, mode: CalcMode.byArea);
      expect(m.map((e) => e.label), ['A_факт', 'v', 'Отклонение от цели']);
      expect(m.map((e) => e.unit), ['м²', 'м/мин', '%']);
      expect(m[0].value, fmt(r.area, 3));
      expect(m[2].value, (r.areaDeviation! * 100).toStringAsFixed(2));
    });

    test('пустые значения — прочерк, не падение', () {
      const r = CalcResult();
      final m = heroMetrics(r, mode: CalcMode.byBeta);
      expect(m[0].value, '—');
      expect(m[1].value, '—');
      expect(m[2].value, '—');
      final ma = heroMetrics(r, mode: CalcMode.byArea);
      expect(ma[2].value, '—');
    });
  });

  group('шкала скорости', () {
    test('диапазон: max(v_доп × 1.5, v × 1.1)', () {
      // Лимит выше скорости: правит v_доп × 1.5.
      expect(speedScaleMax(0.5, 1.2), closeTo(1.8, 1e-12));
      // Скорость выше лимита (перегруз): правит v × 1.1, маркер в поле.
      expect(speedScaleMax(1.0, 0.55), closeTo(1.1, 1e-12));
      expect(speedScaleMax(1.0, 0.55) >= 1.0, isTrue);
      // Равенство зон: v == v_доп.
      expect(speedScaleMax(1.0, 1.0), closeTo(1.5, 1e-12));
    });
  });

  group('чипы статусов', () {
    test('красный при любом notApplicable', () {
      expect(
          chipSeverity([CheckStatus.ok, CheckStatus.notApplicable]),
          ChipSeverity.notApplicable);
      expect(
          chipSeverity([CheckStatus.warning, CheckStatus.notApplicable]),
          ChipSeverity.notApplicable);
    });

    test('жёлтый при warning без notApplicable', () {
      expect(chipSeverity([CheckStatus.ok, CheckStatus.warning]),
          ChipSeverity.warning);
      expect(chipSeverity([CheckStatus.warning]), ChipSeverity.warning);
    });

    test('иначе зелёный (ok/unknown/пусто)', () {
      expect(chipSeverity([CheckStatus.ok]), ChipSeverity.ok);
      expect(chipSeverity([CheckStatus.unknown]), ChipSeverity.ok);
      expect(chipSeverity(const []), ChipSeverity.ok);
    });

    test('гофрировка: warning → жёлтый, иначе зелёный', () {
      expect(pleatSeverity(PleatStatus.warning), ChipSeverity.warning);
      expect(pleatSeverity(PleatStatus.ok), ChipSeverity.ok);
      expect(pleatSeverity(PleatStatus.unknown), ChipSeverity.ok);
    });

    test('применимость объединяет температуру, химстойкость, H_max', () {
      const base = CalcResult();
      expect(applicabilitySeverity(base), ChipSeverity.ok);
      expect(
          applicabilitySeverity(const CalcResult(
              temperatureStatus: CheckStatus.notApplicable)),
          ChipSeverity.notApplicable);
      expect(
          applicabilitySeverity(
              const CalcResult(chemStatus: CheckStatus.notApplicable)),
          ChipSeverity.notApplicable);
      expect(
          applicabilitySeverity(
              const CalcResult(hMaxStatus: CheckStatus.warning)),
          ChipSeverity.warning);
      // warning + notApplicable → красный.
      expect(
          applicabilitySeverity(const CalcResult(
              hMaxStatus: CheckStatus.warning,
              chemStatus: CheckStatus.notApplicable)),
          ChipSeverity.notApplicable);
    });
  });
}
