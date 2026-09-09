import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:flutter_test/flutter_test.dart';

/// Тесты константы конструкции C (#26, #117).
///
/// После #117 (шаг 6): C — фиксированное умолчание ядра (`kDefaultConstructionC`),
/// калибратор и поле настроек удалены. Осталась проводка C в ядро — как
/// умолчание и как явное значение (воспроизведение старой карточки, формат
/// обмена `.fcards` не тронут).
void main() {
  group('проводка C в расчёт', () {
    const values = {
      'height': 600.0,
      'dOut': 400.0,
      'dIn': 260.0,
      // #80: UI-дефолт крышек — 30 (решение заказчика), ядро — 35;
      // проверка C не зависит от дефолта крышек, значение зафиксировано.
      'capsHeight': 35.0,
      'beta': 7.0,
      'flow': 3000.0,
    };

    test('умолчание C = kDefaultConstructionC (12) доходит до ядра', () {
      final mode = kModes.first; // Цилиндр β
      final r = FilterCalculator.calculate(mode.buildInputs(values));
      expect(r.filtrationSpeed, isNotNull);
      expect(r.pressureDropConstruction,
          kDefaultConstructionC * r.filtrationSpeed!);
    });

    test('явное C (воспроизведение старой карточки) доходит до ядра', () {
      final mode = kModes.first;
      final r = FilterCalculator.calculate(
          mode.buildInputs(values, constructionC: 200));
      expect(r.filtrationSpeed, isNotNull);
      expect(r.pressureDropConstruction, 200 * r.filtrationSpeed!);
    });

    test('на расчётных экранах поля C нет', () {
      for (final mode in kModes) {
        expect(mode.fields.any((f) => f.key == 'constructionC'), isFalse,
            reason: mode.title);
        expect(
            mode.fields.any(
                (f) => f.label.toLowerCase().contains('конструкц')),
            isFalse,
            reason: mode.title);
      }
    });
  });
}
