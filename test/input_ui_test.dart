import 'package:filter_calculator/data/material.dart';
import 'package:filter_calculator/engine/calculator.dart';
import 'package:filter_calculator/ui/fields.dart';
import 'package:flutter_test/flutter_test.dart';

/// Тесты UI ввода 2.0 (#28): чистая логика форматтера, полноты ввода,
/// валидации ΔP₀ и проводки условий в ядро.
void main() {
  group('форматтер числового ввода', () {
    TextEditingValue apply(String oldText, String newText) =>
        kNumberInputFormatter.formatEditUpdate(
            TextEditingValue(text: oldText), TextEditingValue(text: newText));

    test('валидные строки проходят', () {
      for (final ok in [
        '', '0', '1', '123456', '1,2', '12.345', '0,001', '12.', '999999,999',
      ]) {
        expect(apply('', ok).text, ok, reason: ok);
      }
      // Допечатка валидного продолжения.
      expect(apply('1', '12').text, '12');
      expect(apply('1,', '1,2').text, '1,2');
    });

    test('невалидные строки отклоняются («1,2,3», «..» и т.п.)', () {
      for (final bad in [
        '1,2,3', '..', '1.2.3', '1234567', '1,2345', 'abc', '1a', '-1',
        ' 1', '1 ',
      ]) {
        expect(apply('', bad).text, '', reason: bad);
      }
      // Отклонение сохраняет прежнее значение.
      expect(apply('1,2', '1,2,3').text, '1,2');
      expect(apply('12', '12..').text, '12');
    });
  });

  group('полнота обязательных полей', () {
    final mode = kModes.first; // Цилиндр β
    Map<String, double> full() => {
          for (final f in mode.fields) f.key: f.defaultValue,
          'dpAllowed': 150,
        };

    test('все заполнены → расчёт разрешён', () {
      expect(missingRequiredInputs(mode, full()), isEmpty);
    });

    test('пустое/непарсящееся обязательное блокирует расчёт', () {
      final values = full()..remove('height');
      expect(missingRequiredInputs(mode, values), contains('height'));
      expect(missingRequiredInputs(mode, full()..remove('dOut')),
          contains('dOut'));
      expect(missingRequiredInputs(mode, full()..remove('thickness')),
          contains('thickness'));
      expect(missingRequiredInputs(mode, full()..remove('flow')),
          contains('flow'));
      expect(missingRequiredInputs(mode, full()..remove('dpAllowed')),
          contains('dpAllowed'));
      // Во всех 4 режимах dpAllowed обязателен.
      for (final m in kModes) {
        expect(requiredInputKeys(m), contains('dpAllowed'), reason: m.title);
      }
    });

    test('исключение — температура газа: пусто легально', () {
      expect(requiredInputKeys(mode), isNot(contains('gasTemperature')));
      final values = full(); // gasTemperature отсутствует
      expect(missingRequiredInputs(mode, values), isEmpty);
    });
  });

  group('допустимое ΔP₀', () {
    test('валидация 50–400 включительно', () {
      expect(dpAllowedError(50), isNull);
      expect(dpAllowedError(150), isNull);
      expect(dpAllowedError(400), isNull);
      expect(dpAllowedError(49.9), isNotNull);
      expect(dpAllowedError(400.1), isNotNull);
      expect(dpAllowedError(49.9), contains('50–400'));
    });

    test('умолчание 150 и обратная совместимость buildInputs', () {
      final mode = kModes.first;
      final values = {
        'height': 600.0, 'dOut': 400.0, 'dIn': 260.0, 'beta': 7.0,
      };
      final i = mode.buildInputs(values);
      // Умолчания как у ядра 2.0 — эталоны #21 неизменны.
      expect(i.dpAllowed, 150);
      expect(i.workMode, WorkMode.pulse);
      expect(i.dustNorm, isNull);
      expect(i.aggressive, isFalse);
      expect(i.permeability, isNull);
      expect(i.gasTemperature, isNull);
      expect(i.constructionC, 12);
    });
  });

  group('проводка условий в ядро', () {
    final mode = kModes.first;
    Map<String, double> values() => {
          'height': 600.0,
          'dOut': 400.0,
          'dIn': 260.0,
          'beta': 7.0,
          'flow': 600.0,
          'thickness': 0.46,
          'dpAllowed': 150,
        };

    test('снимок материала даёт P/плотность/tMax/химстойкость', () {
      final i = mode.buildInputs(values(),
          material: const MaterialSnapshot(
              name: 'М704',
              density: 180,
              t: 0.46,
              perm: 215,
              tMax: 130,
              chemResistant: false,
              hMax: 70));
      expect(i.permeability, 215);
      expect(i.mediaDensity, 180);
      expect(i.tMax, 130);
      expect(i.chemResistant, isFalse);
      expect(i.hMax, 70);
      // Толщина — из редактируемого поля, не из снимка.
      expect(i.thickness, 0.46);
    });

    test('норма по пыли — только в импульсном режиме', () {
      expect(effectiveDustNorm(WorkMode.pulse, 0.55), 0.55);
      expect(effectiveDustNorm(WorkMode.static_, 0.55), isNull);
      expect(effectiveDustNorm(WorkMode.pulse, null), isNull);

      final pulse = mode.buildInputs(values(),
          workMode: WorkMode.pulse,
          dustNorm: effectiveDustNorm(WorkMode.pulse, 0.55));
      expect(pulse.dustNorm, 0.55);
      final static_ = mode.buildInputs(values(),
          workMode: WorkMode.static_,
          dustNorm: effectiveDustNorm(WorkMode.static_, 0.55));
      expect(static_.workMode, WorkMode.static_);
      expect(static_.dustNorm, isNull); // статик — норма не передаётся
    });

    test('условия доходят до результата расчёта', () {
      // М704, пыль 0.55, импульс: v_доп = min(byPressure, 0.55).
      final r = FilterCalculator.calculate(mode.buildInputs(values(),
          material: const MaterialSnapshot(
              name: 'М704', density: 180, t: 0.46, perm: 215),
          workMode: WorkMode.pulse,
          dustNorm: 0.55));
      expect(r.velocityAllowed, closeTo(0.55, 1e-9));
      // Статический: та же пыль игнорируется — v_доп по потолку
      // (при C=12 ΔP₀ больше не лимитирует: byPressure ≈ 5.45 > 1.2).
      final rs = FilterCalculator.calculate(mode.buildInputs(values(),
          material: const MaterialSnapshot(
              name: 'М704', density: 180, t: 0.46, perm: 215),
          workMode: WorkMode.static_,
          dustNorm: effectiveDustNorm(WorkMode.static_, 0.55)));
      expect(rs.velocityAllowed, closeTo(1.2, 1e-9));
    });
  });

  group('полей v_цел/v_макс/d нет (#28: не добавлять)', () {
    test('ни в одном режиме нет удалённых полей', () {
      for (final mode in kModes) {
        for (final removed in ['vTarget', 'vMax', 'd', 'radialTolerance']) {
          expect(mode.fields.any((f) => f.key == removed), isFalse,
              reason: '${mode.title}: $removed');
        }
      }
    });
  });
}
