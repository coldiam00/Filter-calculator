import 'package:flutter/services.dart';

import '../data/material.dart' show MaterialSnapshot;
import '../engine/calculator.dart';

/// Строгий форматтер числового ввода (#28): до 6 цифр целой части,
/// необязательная дробная до 3 знаков, разделитель «.» или «,».
/// «1,2,3» и «..» не вводятся: невалидная правка отклоняется целиком
/// (прежнее значение сохраняется).
final kNumberInputFormatter = StrictDecimalInputFormatter();

/// Реализация [kNumberInputFormatter]: паттерн ^\d{0,6}([.,]\d{0,3})?$
/// применяется ко всей строке; FilteringTextInputFormatter.allow не
/// подходит — он фильтрует совпадения и при анкорном паттерне стирал
/// бы поле на невалидном символе.
class StrictDecimalInputFormatter extends TextInputFormatter {
  static final _pattern = RegExp(r'^\d{0,6}([.,]\d{0,3})?$');

  @override
  TextEditingValue formatEditUpdate(
          TextEditingValue oldValue, TextEditingValue newValue) =>
      _pattern.hasMatch(newValue.text) ? newValue : oldValue;
}

/// Допустимое сопротивление чистого картриджа ΔP₀: поле условий (#28).
const kDpAllowedField = FieldDef(
  key: 'dpAllowed',
  label: 'Допустимое ΔP₀ чистого картриджа',
  unit: 'Па',
  hint:
      'Из паспорта установки или по возможностям вентилятора. Типично '
      '100–250 Па. Это сопротивление картриджа целиком — вводится как есть, '
      'пересчитывать не нужно',
  defaultValue: 150,
);

/// Температура газа: единственное НЕОБЯЗАТЕЛЬНОЕ поле (пусто легально —
/// контроль «—»). defaultValue не подставляется в текст поля.
const kGasTemperatureField = FieldDef(
  key: 'gasTemperature',
  label: 'Температура газа',
  unit: '°C',
  hint: 'Пусто — температура не задана, контроль не выполняется («—»)',
  defaultValue: 0,
);

/// Диапазон допустимого ΔP₀ (задание #28).
const kMinDpAllowed = 50.0;
const kMaxDpAllowed = 400.0;

/// Ошибка диапазона ΔP₀; null — значение корректно (отсутствие значения
/// покрывается [missingRequiredInputs]).
String? dpAllowedError(double v) => (v < kMinDpAllowed || v > kMaxDpAllowed)
    ? 'Вне диапазона ${kMinDpAllowed.toStringAsFixed(0)}–${kMaxDpAllowed.toStringAsFixed(0)} Па'
    : null;

/// Обязательные поля расчёта: все поля режима + ΔP₀.
/// Исключение — температура газа (пусто легально).
Set<String> requiredInputKeys(ModeDef mode) =>
    {...mode.fields.map((f) => f.key), kDpAllowedField.key};

/// Ключи обязательных полей без заданного значения (пустое или
/// непарсящееся). Расчёт при непустом результате НЕ выполняется.
List<String> missingRequiredInputs(ModeDef mode, Map<String, double> values) =>
    [for (final key in requiredInputKeys(mode)) if (values[key] == null) key];

/// Норма по пыли действует только в импульсном режиме (#28);
/// в статическом в расчёт уходит null.
double? effectiveDustNorm(WorkMode mode, double? dustNorm) =>
    mode == WorkMode.pulse ? dustNorm : null;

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
  ///
  /// [constructionC] — константа конструкции из настроек (#26);
  /// на расчётных экранах поля C нет. null → умолчание ядра
  /// (135, Excel Материалы!D26).
  ///
  /// Условия задачи (#28): [material] — снимок выбранного материала
  /// (permeability/плотность/H_max/tMax/химстойкость), [workMode] —
  /// режим работы, [dustNorm] — норма по пыли (только в импульсном
  /// режиме; в статическом передавать null), [aggressive] — среда.
  /// ΔP₀ и температура — в [values] (ключи dpAllowed / gasTemperature).
  /// Всё с null-умолчаниями — поведение по умолчанию как у ядра 2.0.
  CalcInputs buildInputs(
    Map<String, double> values, {
    double? constructionC,
    MaterialSnapshot? material,
    WorkMode? workMode,
    double? dustNorm,
    bool? aggressive,
  }) {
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
      capsHeight: v('capsHeight', 35),
      kEff: v('kEff', 1.0),
      gap: v('gap', 2.0),
      flow: v('flow'),
      constructionC: constructionC ?? 135, // Excel Материалы!D26
      // Условия задачи (#28); умолчания совпадают с ядром 2.0.
      workMode: workMode ?? WorkMode.pulse,
      dustNorm: dustNorm,
      dpAllowed: v('dpAllowed', 150),
      gasTemperature: values['gasTemperature'], // пусто легально
      aggressive: aggressive ?? false,
      permeability: material?.perm,
      mediaDensity: material?.density,
      hMax: material?.hMax,
      tMax: material?.tMax,
      chemResistant: material?.chemResistant,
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
const _capsHeightCyl = FieldDef(
  key: 'capsHeight',
  label: 'Высота крышек суммарная (h)',
  unit: 'мм',
  hint: 'Крышки + герметик сверху и снизу; уменьшает высоту полотна по оси',
  defaultValue: 30, // решение заказчика (#80): было 35
);
const _capsHeightCone = FieldDef(
  key: 'capsHeight',
  label: 'Высота крышек суммарная (h)',
  unit: 'мм',
  hint: 'Крышки + герметик; уменьшает рабочую образующую',
  defaultValue: 30, // решение заказчика (#80): было 35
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
      _capsHeightCyl,
      _kEff,
      _gap,
      _flow(3000),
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
      _capsHeightCyl,
      _kEff,
      _gap,
      _flow(800),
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
      _capsHeightCone,
      _kEff,
      _gap,
      _flow(300),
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
      _capsHeightCone,
      _kEff,
      _gap,
      _flow(350),
    ],
  ),
];
