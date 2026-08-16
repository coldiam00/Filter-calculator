import 'package:flutter/material.dart';

import '../engine/calculator.dart';

/// Форматирование чисел в результатах.
String fmt(double? v, [int digits = 2]) {
  if (v == null) return '—';
  return v.toStringAsFixed(digits);
}

class _Row {
  final String label;
  final String value;
  final String unit;
  final Color? valueColor;
  final String? note;

  const _Row(this.label, this.value, this.unit,
      {this.valueColor, this.note});
}

/// Карточка результатов расчёта с цветовой индикацией статусов.
class ResultsView extends StatelessWidget {
  final CalcResult result;
  final bool isCone;
  final bool isByArea;

  const ResultsView({
    super.key,
    required this.result,
    required this.isCone,
    required this.isByArea,
  });

  static const _green = Color(0xFF2E7D32);
  static const _amber = Color(0xFFF9A825);
  static const _red = Color(0xFFC62828);

  @override
  Widget build(BuildContext context) {
    final r = result;

    if (r.errors.isNotEmpty) {
      return Card(
        color: _red.withValues(alpha: 0.08),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Icon(Icons.error_outline, color: _red),
                const SizedBox(width: 8),
                Text('Ошибка в исходных данных',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(color: _red)),
              ]),
              const SizedBox(height: 8),
              for (final e in r.errors)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(e, style: const TextStyle(color: _red)),
                ),
              if (r.warnings.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final w in r.warnings)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('⚠ $w', style: const TextStyle(color: _amber)),
                  ),
              ],
            ],
          ),
        ),
      );
    }

    final (speedColor, speedText) = switch (r.speedStatus) {
      SpeedStatus.normal => (_green, 'Норма'),
      SpeedStatus.acceptable => (_amber, 'Допустимо'),
      SpeedStatus.overload => (_red, 'Перегруз'),
      SpeedStatus.none => (null, null),
    };
    final (pleatColor, pleatText) = switch (r.pleatStatus) {
      PleatStatus.ok => (_green, 'ОК'),
      PleatStatus.warning => (_red, 'Складки сомкнуты у сердцевины'),
      PleatStatus.unknown => (null, null),
    };

    final rows = <_Row>[
      _Row('Высота гофры (H)', fmt(r.pleatHeight), 'мм'),
      if (isCone) ...[
        _Row('Образующая конуса (l)', fmt(r.coneSlant), 'мм'),
        _Row('Средний диаметр (D_eff)', fmt(r.dEff), 'мм'),
        _Row('Рабочая образующая (l_раб)', fmt(r.workingLength), 'мм'),
      ] else
        _Row('Рабочая высота полотна (L_раб)', fmt(r.workingLength), 'мм'),
      _Row('Шаг гофры расчётный (W)', fmt(r.pitchCalc), 'мм'),
      _Row('Число гофр (N)', r.pleatCount?.toString() ?? '—', 'шт',
          note: 'Округлено вниз до целого'),
      _Row('Шаг гофры фактический (W_факт)', fmt(r.pitchFact), 'мм'),
      _Row('β фактический', fmt(r.betaFact), '—'),
      _Row('Длина одной гофры (L_pleat)', fmt(r.pleatLength), 'мм'),
      _Row('Общая длина гофры (L_total)', fmt(r.totalLength, 3), 'м'),
      _Row(isByArea ? 'Площадь фактическая (A_факт)' : 'Площадь фильтрации (A)',
          fmt(r.area, 3), 'м²'),
      if (isByArea)
        _Row(
            'Отклонение от цели',
            r.areaDeviation == null
                ? '—'
                : (r.areaDeviation! * 100).toStringAsFixed(2),
            '%',
            note: 'Всегда ≤ 0 из-за округления N вниз'),
      _Row('Эффективная площадь (A_eff)', fmt(r.areaEff, 3), 'м²'),
      _Row('Скорость фильтрации (v)', fmt(r.filtrationSpeed), 'м/мин',
          valueColor: speedColor,
          note: speedText == null ? null : 'Статус: $speedText'),
      _Row('Требуемая площадь (A_треб)', fmt(r.areaRequired, 3), 'м²',
          note: 'Для подбора переносите в обратный режим'),
      _Row('Допустимый расход (Q_max)', fmt(r.flowMax, 1), 'м³/ч',
          note: 'Сколько картридж потянет без перегруза'),
      _Row(
          'Шаг у сердцевины (W_in)',
          fmt(r.pitchInner),
          'мм',
          valueColor: pleatColor,
          note: pleatText),
      _Row('Мин. допустимый W_in (2t+g)', fmt(r.pitchInnerMin), 'мм'),
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text('Результат',
                  style: Theme.of(context).textTheme.titleMedium),
            ),
            if (speedText != null || pleatText != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  if (speedText != null)
                    _StatusChip(
                        color: speedColor!,
                        icon: Icons.speed,
                        text: 'Скорость: $speedText'),
                  if (pleatText != null)
                    _StatusChip(
                        color: pleatColor!,
                        icon: pleatColor == _green
                            ? Icons.check_circle_outline
                            : Icons.warning_amber,
                        text: 'Гофрировка: $pleatText'),
                ]),
              ),
            if (r.warnings.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final w in r.warnings)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(children: [
                          const Icon(Icons.warning_amber,
                              size: 16, color: _amber),
                          const SizedBox(width: 6),
                          Expanded(
                              child: Text(w,
                                  style: const TextStyle(color: _amber))),
                        ]),
                      ),
                  ],
                ),
              ),
            for (final row in rows) _ResultRow(row: row),
          ],
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final Color color;
  final IconData icon;
  final String text;

  const _StatusChip(
      {required this.color, required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 6),
        Text(text,
            style: TextStyle(color: color, fontWeight: FontWeight.w600)),
      ]),
    );
  }
}

class _ResultRow extends StatelessWidget {
  final _Row row;

  const _ResultRow({required this.row});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic, children: [
          Expanded(
            child: Text(row.label, style: theme.textTheme.bodyMedium),
          ),
          const SizedBox(width: 12),
          Text(
            row.value,
            style: theme.textTheme.titleMedium?.copyWith(
              fontFeatures: const [],
              color: row.valueColor,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 4),
          Text(row.unit, style: theme.textTheme.bodySmall),
        ]),
        if (row.note != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(row.note!,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.hintColor)),
          ),
      ]),
    );
  }
}
