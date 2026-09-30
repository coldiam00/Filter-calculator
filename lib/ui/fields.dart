import 'dart:math' as math;

import 'package:flutter/services.dart';

import '../data/material.dart' show MaterialSnapshot;
import '../engine/calculator.dart';

/// Строгий форматтер числового ввода (#28): до 6 цифр целой части,
/// необязательная дробная до 3 знаков, разделитель «.» или «,».
/// «1,2,3» и «..» не вводятся: невалидная правка отклоняется целиком
/// (прежнее значение сохраняется).
final kNumberInputFormatter = StrictDecimalInputFormatter();

/// Строгий форматтер целого ввода (#63): только цифры, до 4 знаков
/// (до 9999 гофр — с запасом к физическому пределу смыкания у
/// сердцевины). Применяется к полю N: «18.5» не вводится в принципе
/// (точка отклоняется как символ).
final kIntegerInputFormatter = StrictIntegerInputFormatter();

/// Реализация [kNumberInputFormatter]: паттерн ^\\d{0,6}([.,]\\d{0,3})?$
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

/// Реализация [kIntegerInputFormatter] (#63): паттерн ^\d{0,4}$,
/// по образцу [StrictDecimalInputFormatter] — невалидная правка
/// отклоняется целиком.
class StrictIntegerInputFormatter extends TextInputFormatter {
  static final _pattern = RegExp(r'^\d{0,4}$');

  @override
  TextEditingValue formatEditUpdate(
          TextEditingValue oldValue, TextEditingValue newValue) =>
      _pattern.hasMatch(newValue.text) ? newValue : oldValue;
}

/// Ключи связанной четвёрки гофрировки (#63 → #94): β ↔ A ↔ N ↔
/// плотность. Ровно одно из них — водящее (последнее отредактированное
/// пользователем), три других выводятся расчётом.
const kPleatGroupKeys = {'beta', 'targetArea', 'pleatCount', 'pleatDensity'};

/// Тройка β ↔ A ↔ N из #63 — подмножество [kPleatGroupKeys] без
/// плотности. Оставлена для тестов механики #63 (З1): их смысл
/// привязан именно к трём ключам.
const kPleatTrioKeys = {'beta', 'targetArea', 'pleatCount'};

/// Ключи полей, где пусто легально (необязательные): измеренный периметр
/// овала (#119). Не входят в обязательные поля; контроллер стартует пустым,
/// пусто → ядро считает наружный периметр по Раманужану.
const kOptionalFieldKeys = {'pOutMeasured'};

/// Относительный допуск проверки соседней floor-ступени (#63): ровно
/// 1e-9. Проверено ревизией: снимает дрейф полностью и не меняет N
/// ни на одном из 20 000 случайных вводов; бо́льшие допуски искажают
/// расчёт. Не ослаблять и не усиливать.
const kNeighborStepTol = 1e-9;

/// Совпадает ли введённое пользователем значение с фактическим
/// значением соседней ступени N₀+1 (относительный допуск 1e-9).
bool matchesNeighborStep(double userValue, double factValue) =>
    (userValue - factValue).abs() <=
    kNeighborStepTol * math.max(userValue.abs(), factValue.abs());

/// Вывод N из пользовательского ввода β или A (#63, правило B):
/// N₀ от движка (результат [direct] в режиме byBeta/byArea) →
/// движок в byN с N₀+1 → если его фактическое значение совпало
/// с введённым с допуском 1e-9 — берётся N₀+1, иначе N₀.
///
/// Геометрических формул здесь нет и быть не должно: экран получает
/// N, W_факт, β_факт и A только из [CalcResult] — дальше появятся
/// формы, у которых периметр не равен π·D.
/// Возвращает null, если движок N не дал (ошибки во входных).
int? derivePleatCount({
  required CalcResult direct,
  required CalcResult Function(int n) runByN,
  required String drivingKey,
  required double userValue,
}) {
  final n0 = direct.pleatCount;
  if (n0 == null) return null;
  final next = runByN(n0 + 1);
  final fact = drivingKey == 'beta' ? next.betaFact : next.area;
  if (fact != null && matchesNeighborStep(userValue, fact)) return n0 + 1;
  return n0;
}

/// Допустимое сопротивление чистого картриджа ΔP₀: поле условий (#28).
const kDpAllowedField = FieldDef(
  key: 'dpAllowed',
  label: 'Допустимое ΔP₀ чистого картриджа',
  unit: 'Па',
  hint:
      'Допустимое сопротивление чистого картриджа — из паспорта установки '
      'или по возможностям вентилятора, типично 100–250 Па. Из него '
      'выводится одно из трёх ограничений допустимой скорости, и с ним же '
      'сравнивается итоговое ΔP₀ картриджа в контроле сопротивления',
  defaultValue: kDefaultDpAllowed,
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

/// Обязательные поля расчёта: все поля режима + ΔP₀, кроме
/// неводящих полей тройки гофрировки (#63: из β/A/N обязательно
/// только водящее [driving]; по умолчанию — β).
/// Исключение — температура газа (пусто легально).
Set<String> requiredInputKeys(ModeDef mode, {String? driving}) {
  final drive = driving ?? mode.defaultDrivingKey;
  return {
    for (final f in mode.fields)
      if ((!kPleatGroupKeys.contains(f.key) || f.key == drive) &&
          !kOptionalFieldKeys.contains(f.key))
        f.key,
    kDpAllowedField.key,
  };
}

/// Ключи обязательных полей без заданного значения (пустое или
/// непарсящееся). Расчёт при непустом результате НЕ выполняется.
List<String> missingRequiredInputs(ModeDef mode, Map<String, double> values,
        {String? driving}) =>
    [
      for (final key in requiredInputKeys(mode, driving: driving))
        if (values[key] == null) key
    ];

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

/// Описание режима расчёта: вкладка приложения — одна на форму (#63).
class ModeDef {
  final String title;
  final String shortTitle;
  final FilterShape shape;

  /// Режим по умолчанию (при открытии экрана и «Новом расчёте»).
  /// Фактический режим расчёта определяется водящим полем тройки
  /// во время ввода (#63) — см. [buildInputs] (параметр [driving]).
  final CalcMode mode;
  final List<FieldDef> fields;

  const ModeDef({
    required this.title,
    required this.shortTitle,
    required this.shape,
    required this.mode,
    required this.fields,
  });

  /// Водящее поле по умолчанию (#63): β для прямого режима.
  String get defaultDrivingKey =>
      mode == CalcMode.byArea ? 'targetArea' : 'beta';

  /// Собирает [CalcInputs] из значений полей.
  ///
  /// [driving] — водящее поле тройки гофрировки (#63): 'beta' /
  /// 'targetArea' / 'pleatCount'; определяет [CalcInputs.mode]
  /// (byBeta / byArea / byN) и какое из связанных полей уходит в ядро.
  /// null — водящее по умолчанию ([defaultDrivingKey]).
  ///
  /// [constructionC] — константа конструкции (обычно умолчание ядра;
  /// ненулевое значение — только воспроизведение старой карточки, #117 шаг 6).
  /// [velocityCeiling] — предельная удельная нагрузка из настроек (#117);
  /// null → умолчание ядра.
  ///
  /// Условия задачи (#28): [material] — снимок выбранного материала
  /// (permeability/плотность/H_max/tMax/химстойкость), [workMode] —
  /// режим работы, [dustNorm] — норма по пыли (только в импульсном
  /// режиме; в статическом передавать null), [aggressive] — среда.
  /// ΔP₀ и температура — в [values] (ключи dpAllowed / gasTemperature).
  /// Всё с null-умолчаниями — поведение по умолчанию как у ядра 2.0.
  CalcInputs buildInputs(
    Map<String, double> values, {
    String? driving,
    double? constructionC,
    double? velocityCeiling,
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

    final calcMode = switch (driving ?? defaultDrivingKey) {
      'targetArea' => CalcMode.byArea,
      'pleatCount' => CalcMode.byN,
      'pleatDensity' => CalcMode.byDensity,
      _ => CalcMode.byBeta,
    };

    // Развилка по форме — switch без default (#87): новая форма в
    // FilterShape — ошибка компиляции здесь, а не «все диаметры null»
    // с падением ядра на null-check в проде.
    final ({
      double? dOut,
      double? dIn,
      double? dOutTop,
      double? dOutBottom,
      double? dInBottom,
      double? aOut,
      double? bOut,
      double? aIn,
      double? bIn,
      double? pOutMeasured,
    }) geo = switch (shape) {
      FilterShape.cylinder => (
          dOut: v('dOut'),
          dIn: v('dIn'),
          dOutTop: null,
          dOutBottom: null,
          dInBottom: null,
          aOut: null,
          bOut: null,
          aIn: null,
          bIn: null,
          pOutMeasured: null,
        ),
      FilterShape.cone => (
          dOut: null,
          dIn: null,
          dOutTop: v('dOutTop'),
          dOutBottom: v('dOutBottom'),
          dInBottom: v('dInBottom'),
          aOut: null,
          bOut: null,
          aIn: null,
          bIn: null,
          pOutMeasured: null,
        ),
      FilterShape.oval => (
          dOut: null,
          dIn: null,
          dOutTop: null,
          dOutBottom: null,
          dInBottom: null,
          aOut: v('aOut'),
          bOut: v('bOut'),
          aIn: v('aIn'),
          bIn: v('bIn'),
          // Пусто легально: raw-null (не v() — у неё fallback-умолчание).
          pOutMeasured: values['pOutMeasured'],
        ),
    };

    return CalcInputs(
      shape: shape,
      mode: calcMode,
      height: v('height'),
      dOut: geo.dOut,
      dIn: geo.dIn,
      dOutTop: geo.dOutTop,
      dOutBottom: geo.dOutBottom,
      dInBottom: geo.dInBottom,
      aOut: geo.aOut,
      bOut: geo.bOut,
      aIn: geo.aIn,
      bIn: geo.bIn,
      pOutMeasured: geo.pOutMeasured,
      beta: calcMode == CalcMode.byBeta ? v('beta') : null,
      targetArea: calcMode == CalcMode.byArea ? v('targetArea') : null,
      pleatCount: calcMode == CalcMode.byN ? v('pleatCount').round() : null,
      pleatDensity: calcMode == CalcMode.byDensity ? v('pleatDensity') : null,
      thickness: v('thickness', 0.6),
      capsHeight: v('capsHeight', 35),
      kEff: v('kEff', kDefaultKEff),
      gap: v('gap', 2.0),
      flow: v('flow'),
      constructionC: constructionC ?? kDefaultConstructionC,
      velocityCeiling: velocityCeiling ?? kDefaultVelocityCeiling,
      // Условия задачи (#28); умолчания совпадают с ядром 2.0.
      workMode: workMode ?? WorkMode.pulse,
      dustNorm: dustNorm,
      dpAllowed: v('dpAllowed', kDefaultDpAllowed),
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

/// Заголовок отчёта по режиму ввода (#63): для byBeta/byArea — ровно
/// те строки, что давали вкладки 2.1.1 (побайтовая идентичность
/// отчётов); для byN — строка режима по форме «Режим ввода: …».
String modeTitleFor(ModeDef mode, CalcMode calcMode) => switch (calcMode) {
      CalcMode.byBeta => '${mode.title} — прямой режим (по β)',
      CalcMode.byArea => '${mode.title} — обратный режим (по площади)',
      CalcMode.byN => '${mode.title} — режим по числу гофр',
      CalcMode.byDensity => '${mode.title} — режим по плотности гофр',
    };

/// Подпись режима ввода для отчёта и списков (#63).
String drivingLabel(CalcMode calcMode) => switch (calcMode) {
      CalcMode.byBeta => 'по β',
      CalcMode.byArea => 'по площади',
      CalcMode.byN => 'по числу гофр',
      CalcMode.byDensity => 'по плотности гофр',
    };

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
  defaultValue: kDefaultKEff,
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

// --- Поля овала (#119) ---

const _aOut = FieldDef(
  key: 'aOut',
  label: 'A — большая ось, наружная',
  unit: 'мм',
  hint: 'Наружный габарит пакета гофр по длинной оси. Размер ПОЛОТНА, '
      'не крышки и не фланца: у Camfil круглое полотно ⌀324 стоит в '
      'квадратном фланце 362×406, у Nordic GT в одной табличке два '
      'наружных числа — фланец ⌀352 и полотно ⌀324',
  defaultValue: 365,
);
const _bOut = FieldDef(
  key: 'bOut',
  label: 'B — малая ось, наружная',
  unit: 'мм',
  hint: 'Наружный габарит пакета гофр по короткой оси. Размер полотна, '
      'не крышки и не фланца. B не может быть больше A',
  defaultValue: 289,
);
const _aIn = FieldDef(
  key: 'aIn',
  label: 'A_in — большая ось по корням складок',
  unit: 'мм',
  hint: 'По КОРНЯМ СКЛАДОК, а не по каталожной сердцевине: каталожный '
      'внутренний размер даётся по сердцевине под подложкой — у DFO отступ '
      '43 мм против 38.1 мм реальной высоты гофры, завышение площади на 13 %',
  defaultValue: 288.8,
);
const _bIn = FieldDef(
  key: 'bIn',
  label: 'B_in — малая ось по корням складок',
  unit: 'мм',
  hint: 'По корням складок, а не по каталожной сердцевине (см. подсказку A_in)',
  defaultValue: 212.8,
);
const _pOutMeasured = FieldDef(
  key: 'pOutMeasured',
  label: 'P измеренный (необязательно)',
  unit: 'мм',
  hint: 'Обмерьте наружный контур гибкой лентой ПО НАРУЖНОЙ ПОВЕРХНОСТИ '
      'пакета гофр (по вершинам складок) в любом месте по высоте и введите '
      'длину. Пусто — периметр считается по Раманужану (эллипс, как у '
      'Donaldson DFO); измеренный периметр точнее и перекрывает формулу',
  defaultValue: 0,
);

// --- Поля тройки гофрировки (#63): β ↔ A ↔ N на одном экране ---

FieldDef _beta(String hint, double def) => FieldDef(
      key: 'beta',
      label: 'Отношение H/W (β)',
      unit: '—',
      hint: hint,
      defaultValue: def,
    );

FieldDef _targetArea(double def) => FieldDef(
      key: 'targetArea',
      label: 'Площадь фильтрации целевая (A)',
      unit: 'м²',
      hint: 'Требуемая площадь — вводится вручную (напр. A_треб из прямого режима)',
      defaultValue: def,
    );

/// Поле N (#63): водящее по умолчанию — β, N подставляется расчётом,
/// поэтому defaultValue 0 в расчёт не идёт. Ввод — целый
/// (StrictIntegerInputFormatter).
/// Подпись уточнена в #94: рядом появилась плотность «на 10 см» — без
/// «всего» два соседних поля про одно и то же путались при беглом вводе.
const _pleatCount = FieldDef(
  key: 'pleatCount',
  label: 'Число гофр — всего (N)',
  unit: 'шт',
  hint: 'Целое число складок по окружности; шаг и β получаются фактические',
  defaultValue: 0,
);

/// Поле плотности гофр (#94): четвёртый вход связки β ↔ A ↔ N ↔
/// плотность. Дробный ввод обязателен (одна гофра «стоит»
/// 0.08–0.14 шт/10 см — два-три знака после запятой). Подсказка по
/// форме: на конусе опора — у нижней крышки (плотность меняется
/// по высоте, вверху она в полтора раза ниже).
FieldDef _pleatDensity(String hint) => FieldDef(
      key: 'pleatDensity',
      label: 'Плотность гофр (на 10 см)',
      unit: 'шт/10 см',
      hint: hint,
      defaultValue: 0,
    );

/// Вкладки приложения (#63): одна на форму. Режимы β/S объединены —
/// водящее поле тройки β ↔ A ↔ N выбирается правкой пользователя,
/// по умолчанию β. Подписи полей, подсказки и defaultValue геометрии
/// не менялись.
final List<ModeDef> kModes = [
  ModeDef(
    title: 'Цилиндр',
    shortTitle: 'Цилиндр',
    shape: FilterShape.cylinder,
    mode: CalcMode.byBeta,
    fields: [
      _heightCyl(600),
      _dOut,
      _dIn,
      _beta(
          'Заданное H/W. Для импульсной очистки оптимум 1.5–3; на плотной гофре встречается 6–7',
          7),
      _targetArea(10),
      _pleatCount,
      _pleatDensity(
          'Посчитайте гофры на участке 10 см по наружной поверхности '
          'гибкой лентой. Точнее — посчитать на 20–30 см и разделить: '
          'точность вырастет во столько же раз'),
      _thickness,
      _capsHeightCyl,
      _kEff,
      _gap,
      _flow(3000),
    ],
  ),
  ModeDef(
    title: 'Конус',
    shortTitle: 'Конус',
    shape: FilterShape.cone,
    mode: CalcMode.byBeta,
    fields: [
      _heightCone,
      _dOutTop,
      _dOutBottom,
      _dInBottom,
      _beta('Заданное H/W на среднем диаметре', 3),
      _targetArea(5.39),
      _pleatCount,
      _pleatDensity(
          'Посчитайте гофры на участке 10 см по наружной поверхности '
          'гибкой лентой, СЧИТАТЬ У НИЖНЕЙ КРЫШКИ — на конусе плотность '
          'меняется по высоте, вверху она в полтора раза ниже. Точнее — '
          'посчитать на 20–30 см и разделить'),
      _thickness,
      _capsHeightCone,
      _kEff,
      _gap,
      _flow(300),
    ],
  ),
  ModeDef(
    title: 'Овал',
    shortTitle: 'Овал',
    shape: FilterShape.oval,
    mode: CalcMode.byBeta,
    fields: [
      _heightCyl(660),
      _aOut,
      _bOut,
      _aIn,
      _bIn,
      _pOutMeasured,
      _beta(
          'Заданное H/W. Для импульсной очистки оптимум 1.5–3; на плотной '
          'гофре встречается 6–7 (у Donaldson DFO — до 13.5)',
          7),
      _targetArea(17.7),
      _pleatCount,
      _pleatDensity(
          'Посчитайте гофры на участке 10 см в любом месте наружной '
          'поверхности гибкой лентой — у овала плотность по высоте не '
          'меняется (в отличие от конуса). Точнее — посчитать на 20–30 см '
          'и разделить'),
      _thickness,
      _capsHeightCyl,
      _kEff,
      _gap,
      _flow(3000),
    ],
  ),
];
