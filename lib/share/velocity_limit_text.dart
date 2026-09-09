import '../engine/calculator.dart';

/// Текст «чем ограничено v_доп» (#117, шаг 4) — единый источник для экрана
/// и отчёта, чтобы они не разошлись. Ядро уже выдаёт три кандидата полями
/// [CalcResult] — здесь только форматирование, никакого пересчёта.
///
/// Возвращает null, если скорость не посчитана (проницаемость не задана).
/// [reason] — фраза причины («упёрлось в …»); [others] — пояснение в скобках
/// с двумя несработавшими величинами (пусто, если показать нечего).
({String reason, String others})? velocityLimitExplanation(CalcResult r) {
  final limit = r.velocityLimit;
  final v = r.velocityAllowed;
  if (v == null || limit == null) return null;

  final reason = switch (limit) {
    VelocityLimit.ceiling => 'упёрлось в предельную нагрузку',
    VelocityLimit.dustNorm => 'упёрлось в норму по типу пыли',
    VelocityLimit.pressure => 'упёрлось в ограничение по ΔP₀',
  };

  String f(double x) => x.toStringAsFixed(2);
  final others = <String>[];
  if (limit != VelocityLimit.pressure && r.velocityByPressure != null) {
    others.add('по ΔP₀ было бы ${f(r.velocityByPressure!)}');
  }
  if (limit != VelocityLimit.dustNorm) {
    final n = r.velocityByDustNorm;
    if (n != null) {
      others.add('по норме для этой пыли ${f(n)}');
    } else {
      // Статический режим: норма по пыли не применяется вовсе (#117, шаг 4).
      others.add('норма по пыли не применяется');
    }
  }
  if (limit != VelocityLimit.ceiling && r.velocityCeiling != null) {
    others.add('по предельной нагрузке ${f(r.velocityCeiling!)}');
  }
  return (
    reason: reason,
    others: others.isEmpty ? '' : '(${others.join(' · ')})',
  );
}
