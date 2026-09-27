import '../data/material.dart';
import '../engine/calculator.dart';

/// Предупреждение о предварительных значениях (#89) — единый источник
/// для текстовой сводки и PDF, чтобы они не разошлись. Здесь ничего не
/// пересчитывается: участие поля читается из [CalcResult] и входов.
///
/// В список попадает только поле с меткой [Provenance.provisional],
/// которое ФАКТИЧЕСКИ участвовало в этом расчёте. Нет метки — «не
/// указано», в список не попадает. Порядок и подписи — как ниже:
///  - `perm`, `t`, `density` — всегда (толщина, изменённая вручную, —
///    всегда, какой бы ни была её метка в снимке: в расчёт ушло число
///    с формы, а не из снимка);
///  - `hMax` — только если `hMaxStatus != unknown`;
///  - `tMax` — только если `temperatureStatus != unknown`;
///  - `chemResistant` — только если среда агрессивная и химстойкость
///    задана. Из ВХОДОВ, не из статуса: при неагрессивной среде ядро
///    ставит `chemStatus = ok`, а не unknown, так что статус участия
///    не кодирует;
///  - норма скорости пыли — только если именно она ограничила v_доп
///    (`velocityLimit == dustNorm`; в статике это невозможно).
/// `cleanClass` в ядро не идёт никогда и в список не попадает.
List<String> provisionalInputs({
  required CalcResult result,
  MaterialSnapshot? material,
  bool thicknessManual = false,
  bool aggressive = false,
  String? dustTypeName,
  ProvenanceMark? dustNormProvenance,
}) {
  bool provisional(String field) =>
      material?.provenance[field]?.tag == Provenance.provisional;
  return [
    if (provisional('perm')) 'проницаемость P',
    if (thicknessManual)
      'толщина t (введена вручную)'
    else if (provisional('t'))
      'толщина t',
    if (provisional('density')) 'плотность полотна',
    if (result.hMaxStatus != CheckStatus.unknown && provisional('hMax'))
      'H_max материала',
    if (result.temperatureStatus != CheckStatus.unknown && provisional('tMax'))
      't_max материала',
    if (aggressive &&
        material?.chemResistant != null &&
        provisional('chemResistant'))
      'химстойкость',
    if (result.velocityLimit == VelocityLimit.dustNorm &&
        dustTypeName != null &&
        dustNormProvenance?.tag == Provenance.provisional)
      'норма скорости пыли «$dustTypeName»',
  ];
}

/// Текст предупреждения для отчёта; null — предварительные значения
/// на результат не повлияли, отчёт остаётся прежним.
String? provisionalWarningText(List<String> fields) => fields.isEmpty
    ? null
    : 'ВНИМАНИЕ: результат зависит от предварительных значений, '
        'не подтверждённых паспортом или замером: ${fields.join(', ')}. '
        'Перед передачей заказчику уточните их.';
