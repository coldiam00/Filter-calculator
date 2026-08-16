import '../engine/calculator.dart';

/// Описание одного поля ввода: подпись, единица, подсказка из Excel,
/// значение по умолчанию и ключ для сборки [CalcInputs].
class FieldDef {
  final String key;
  final String label;
  final String unit;
  final String hint;
  final double defaultValue;

  const FieldDef({
    required this.key,
    required this.label,
    required this.unit,
    required this.hint,
    required this.defaultValue,
  });
}

/// Описание режима расчёта: вкладка приложения.
class ModeDef {
  final String title;
  final String shortTitle;
  final FilterShape shape;
  final CalcMode mode;
  final List<FieldDef> fields;

  const ModeDef({
    required this.title,
    required this.shortTitle,
    required this.shape,
    required this.mode,
    required this.fields,
  });

  /// Собирает [CalcInputs] из значений полей.
  CalcInputs buildInputs(Map<String, double> values) {
    double v(String key, [double fallback = 0]) =>
        values[key] ??
        fields
            .firstWhere((f) => f.key == key,
                orElse: () =>
                    FieldDef(key: key, label: '', unit: '', hint: '', defaultValue: fallback))
            .defaultValue;

    return CalcInputs(
      shape: shape,
      mode: mode,
      height: v('height'),
      dOut: shape == FilterShape.cylinder ? v('dOut') : null,
      dIn: shape == FilterShape.cylinder ? v('dIn') : null,
      dOutTop: shape == FilterShape.cone ? v('dOutTop') : null,
      dOutBottom: shape == FilterShape.cone ? v('dOutBottom') : null,
      dInBottom: shape == FilterShape.cone ? v('dInBottom') : null,
      beta: mode == CalcMode.byBeta ? v('beta') : null,
      targetArea: mode == CalcMode.byArea ? v('targetArea') : null,
      thickness: v('thickness', 0.6),
      radialTolerance: v('radialTolerance'),
      capsHeight: v('capsHeight'),
      kEff: v('kEff', 1.0),
      gap: v('gap', 2.0),
      flow: v('flow'),
      vTarget: v('vTarget', 1.0),
      vMax: v('vMax', 1.3),
    );
  }
}

// --- Общие поля (из листов Excel) ---

const _thickness = FieldDef(
  key: 'thickness',
  label: 'Толщина материала (t)',
  unit: 'мм',
  hint: 'Толщина фильтровального полотна; типово 0.5–0.7',
  defaultValue: 0.6,
);
const _radialTolerance = FieldDef(
  key: 'radialTolerance',
  label: 'Погрешность радиальная (d)',
  unit: 'мм',
  hint: 'Уменьшает глубину гофры: внутр. сетка, допуски гофрировки',
  defaultValue: 0,
);
const _capsHeightCyl = FieldDef(
  key: 'capsHeight',
  label: 'Высота крышек суммарная (h)',
  unit: 'мм',
  hint: 'Крышки + герметик сверху и снизу; уменьшает высоту полотна по оси',
  defaultValue: 0,
);
const _capsHeightCone = FieldDef(
  key: 'capsHeight',
  label: 'Высота крышек суммарная (h)',
  unit: 'мм',
  hint: 'Крышки + герметик; уменьшает рабочую образующую',
  defaultValue: 0,
);
const _kEff = FieldDef(
  key: 'kEff',
  label: 'Коэфф. использования площади (k_eff)',
  unit: '—',
  hint: 'Мёртвые зоны у крышек и корней гофр; обычно 0.85–0.95',
  defaultValue: 1.0,
);
const _gap = FieldDef(
  key: 'gap',
  label: 'Мин. зазор между складками (g)',
  unit: 'мм',
  hint: 'Запас на регенерацию; используется в контроле W_in',
  defaultValue: 2.0,
);
const _vTarget = FieldDef(
  key: 'vTarget',
  label: 'Целевая скорость (v_цел)',
  unit: 'м/мин',
  hint: 'Норма для вашего материала и пыли; ориентир 0.8–1.2',
  defaultValue: 1.0,
);
const _vMax = FieldDef(
  key: 'vMax',
  label: 'Предельная скорость (v_макс)',
  unit: 'м/мин',
  hint: 'Выше — перегруз; должна быть ≥ v_цел',
  defaultValue: 1.3,
);

FieldDef _flow(double def) => FieldDef(
      key: 'flow',
      label: 'Расход воздуха (Q)',
      unit: 'м³/ч',
      hint: 'Планируемый расход через картридж; 0 — не считать скорость',
      defaultValue: def,
    );

// --- Поля цилиндра ---

FieldDef _heightCyl(double def) => FieldDef(
      key: 'height',
      label: 'Высота картриджа (L)',
      unit: 'мм',
      hint: 'Полная высота картриджа по оси',
      defaultValue: def,
    );

const _dOut = FieldDef(
  key: 'dOut',
  label: 'Внешний диаметр гофры (D_out)',
  unit: 'мм',
  hint: 'Наружный диаметр пакета гофр',
  defaultValue: 400,
);
const _dIn = FieldDef(
  key: 'dIn',
  label: 'Внутренний диаметр гофры (D_in)',
  unit: 'мм',
  hint: 'Диаметр по корням складок (у сердцевины)',
  defaultValue: 260,
);

// --- Поля конуса ---

const _heightCone = FieldDef(
  key: 'height',
  label: 'Высота конуса по оси (L)',
  unit: 'мм',
  hint: 'Расстояние от нижнего торца до верхнего по оси',
  defaultValue: 1000,
);
const _dOutTop = FieldDef(
  key: 'dOutTop',
  label: 'Внешний диаметр ВЕРХ (D_out_top)',
  unit: 'мм',
  hint: 'Наружный диаметр пакета гофр вверху',
  defaultValue: 338,
);
const _dOutBottom = FieldDef(
  key: 'dOutBottom',
  label: 'Внешний диаметр НИЗ (D_out_bottom)',
  unit: 'мм',
  hint: 'Наружный диаметр пакета гофр внизу',
  defaultValue: 225,
);
const _dInBottom = FieldDef(
  key: 'dInBottom',
  label: 'Внутренний диаметр НИЗ (D_in_bottom)',
  unit: 'мм',
  hint: 'Диаметр по корням складок внизу — лимитирует глубину гофры',
  defaultValue: 135.47,
);

/// Все 4 режима приложения (по листам Excel).
final List<ModeDef> kModes = [
  ModeDef(
    title: 'Цилиндр — прямой режим (по β)',
    shortTitle: 'Цилиндр β',
    shape: FilterShape.cylinder,
    mode: CalcMode.byBeta,
    fields: [
      _heightCyl(600),
      _dOut,
      _dIn,
      const FieldDef(
        key: 'beta',
        label: 'Pleat ratio (β)',
        unit: '—',
        hint: 'Заданное H/W. Оптимум для импульсной очистки 1.5–3; у нас обычно 6–7',
        defaultValue: 7,
      ),
      _thickness,
      _radialTolerance,
      _capsHeightCyl,
      _kEff,
      _gap,
      _flow(3000),
      _vTarget,
      _vMax,
    ],
  ),
  ModeDef(
    title: 'Цилиндр — обратный режим (по площади)',
    shortTitle: 'Цилиндр S',
    shape: FilterShape.cylinder,
    mode: CalcMode.byArea,
    fields: [
      _heightCyl(660),
      const FieldDef(
        key: 'dOut',
        label: 'Внешний диаметр гофры (D_out)',
        unit: 'мм',
        hint: 'Наружный диаметр пакета гофр',
        defaultValue: 350,
      ),
      _dIn,
      const FieldDef(
        key: 'targetArea',
        label: 'Площадь фильтрации целевая (A)',
        unit: 'м²',
        hint: 'Требуемая площадь — вводится вручную (напр. A_треб из прямого режима)',
        defaultValue: 10,
      ),
      _thickness,
      _radialTolerance,
      _capsHeightCyl,
      _kEff,
      _gap,
      _flow(800),
      _vTarget,
      _vMax,
    ],
  ),
  ModeDef(
    title: 'Конус — прямой режим (по β)',
    shortTitle: 'Конус β',
    shape: FilterShape.cone,
    mode: CalcMode.byBeta,
    fields: [
      _heightCone,
      _dOutTop,
      _dOutBottom,
      _dInBottom,
      const FieldDef(
        key: 'beta',
        label: 'Pleat ratio (β)',
        unit: '—',
        hint: 'Заданное H/W на среднем диаметре',
        defaultValue: 3,
      ),
      _thickness,
      _radialTolerance,
      _capsHeightCone,
      _kEff,
      _gap,
      _flow(300),
      _vTarget,
      _vMax,
    ],
  ),
  ModeDef(
    title: 'Конус — обратный режим (по площади)',
    shortTitle: 'Конус S',
    shape: FilterShape.cone,
    mode: CalcMode.byArea,
    fields: [
      _heightCone,
      _dOutTop,
      _dOutBottom,
      _dInBottom,
      const FieldDef(
        key: 'targetArea',
        label: 'Площадь фильтрации целевая (A)',
        unit: 'м²',
        hint: 'Требуемая площадь — вводится вручную (напр. A_треб из прямого режима)',
        defaultValue: 5.39,
      ),
      _thickness,
      _radialTolerance,
      _capsHeightCone,
      _kEff,
      _gap,
      _flow(350),
      _vTarget,
      _vMax,
    ],
  ),
];
