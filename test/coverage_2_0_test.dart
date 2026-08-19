import 'package:filter_calculator/engine/calculator.dart';
import 'package:flutter_test/flutter_test.dart';

/// Аудит покрытия обязательных сценариев 2.0 (issue #32, спецификация
/// 11-tests.md). Сценарии 1–4, 6–8 уже покрыты calculator_test.dart,
/// dust_catalog_test.dart и input_ui_test.dart (таблица — в отчёте PR).
/// Здесь — недостающий вариант сценария 5: проницаемость не задана (null).
void main() {
  group('сценарий 5 (вариант null): проницаемость не задана', () {
    test('P = null → ΔP₀ полотна и v_доп null, ошибок нет, расчёт идёт', () {
      // permeability опущена → null. Ожидания — только null/notNull
      // (без новых числовых констант): код делит ветку null/0 одинаково.
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 400,
        dIn: 260,
        beta: 7,
        flow: 600,
      ));
      expect(r.errors, isEmpty);
      expect(r.pressureDropMedia, isNull);
      expect(r.pressureDropTotal, isNull);
      expect(r.velocityAllowed, isNull);
      expect(r.pressureStatus, CheckStatus.unknown);
      // Расчёт геометрии и скорости идёт.
      expect(r.filtrationSpeed, isNotNull);
      expect(r.area, isNotNull);
      expect(r.pleatCount, isNotNull);
    });
  });
}
