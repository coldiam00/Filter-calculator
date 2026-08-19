/// Калибратор константы конструкции C (Па на м/мин) — чистая функция.
///
/// Обратная задача к аддитивной модели ядра 2.0: по измеренному
/// сопротивлению чистого картриджа выделяет долю конструкции:
///   v = Q / (60 · A)                          (м/мин)
///   ΔP_полотна = 200 · (v · 1000 / 60) / P    (Па, как в FilterCalculator)
///   C = (ΔP_изм − ΔP_полотна) / v             (Па на м/мин)
library;

/// Результат калибровки C: шаги расчёта плюс итог или сообщение об ошибке.
class CalibrateCResult {
  /// Скорость фильтрации в замере, м/мин (null при некорректном вводе).
  final double? velocity;

  /// Расчётное сопротивление полотна при [velocity], Па (null при ошибке ввода).
  final double? mediaDrop;

  /// Калиброванная константа C, Па на м/мин; null, если результат
  /// сохранять нельзя (ошибка ввода или ΔP_изм ≤ ΔP_полотна).
  final double? c;

  /// Сообщение об ошибке (null при успехе).
  final String? error;

  const CalibrateCResult._(this.velocity, this.mediaDrop, this.c, this.error);

  factory CalibrateCResult.ok(double velocity, double mediaDrop, double c) =>
      CalibrateCResult._(velocity, mediaDrop, c, null);

  factory CalibrateCResult.fail(String error, {double? velocity, double? mediaDrop}) =>
      CalibrateCResult._(velocity, mediaDrop, null, error);

  bool get isValid => c != null;
}

/// Сообщение при ΔP_изм ≤ ΔP_полотна (текст из задания #26).
const kCalibrateCLowMeasurementError =
    'Измеренное сопротивление меньше расчётного сопротивления полотна: '
    'проверьте расход, площадь или проницаемость';

/// Калибровка C по замеру чистого картриджа.
///
/// [area] — площадь картриджа A, м²; [flow] — расход Q, м³/ч;
/// [permeability] — проницаемость полотна P, л/(м²·с);
/// [dpMeasured] — измеренное сопротивление чистого картриджа ΔP_изм, Па.
///
/// При ΔP_изм ≤ ΔP_полотна возвращает [kCalibrateCLowMeasurementError],
/// результат не сохранять ([CalibrateCResult.c] == null).
CalibrateCResult calibrateConstructionC({
  required double area,
  required double flow,
  required double permeability,
  required double dpMeasured,
}) {
  if (area <= 0) {
    return CalibrateCResult.fail('Площадь картриджа должна быть больше нуля');
  }
  if (flow <= 0) {
    return CalibrateCResult.fail('Расход должен быть больше нуля');
  }
  if (permeability <= 0) {
    return CalibrateCResult.fail('Проницаемость должна быть больше нуля');
  }
  final v = flow / (60 * area);
  final dpMedia = 200 * (v * 1000 / 60) / permeability; // как в ядре 2.0
  if (dpMeasured <= dpMedia) {
    return CalibrateCResult.fail(kCalibrateCLowMeasurementError,
        velocity: v, mediaDrop: dpMedia);
  }
  return CalibrateCResult.ok(v, dpMedia, (dpMeasured - dpMedia) / v);
}
