/// Расчётное ядро «Калькулятора картриджных фильтров» v2.0.
///
/// Точный порт формул из «Калькулятор фильтров 4.11.xlsx»:
/// 4 режима — Цилиндр_β, Цилиндр_S, Конус_β, Конус_S.
///
/// Отличие от 1.1.0: допустимая скорость больше не задаётся вручную
/// (v_цел/v_макс удалены), а выводится из аддитивной модели сопротивления
/// чистого картриджа и нормы по пыли.
library;

import 'dart:math' as math;

/// Форма картриджа.
enum FilterShape { cylinder, cone, oval }

/// Режим расчёта: прямой (по β), обратный (по целевой площади)
/// или по числу гофр N.
enum CalcMode { byBeta, byArea, byN, byDensity }

/// Режим работы фильтра: импульсная продувка / статический (без продувки).
enum WorkMode { pulse, static_ }

/// Статус гофрировки (контроль смыкания складок у сердцевины).
enum PleatStatus { unknown, ok, warning }

/// Статус контроля применимости.
///
/// [unknown] — данных недостаточно (в Excel «—»); [ok] — контроль пройден;
/// [warning] — внимание; [notApplicable] — материал/режим неприменим
/// (в Excel «НЕ ПРИМЕНИМ» / «ПЕРЕГРУЗ»). Ни один статус не блокирует расчёт.
enum CheckStatus { unknown, ok, warning, notApplicable }

/// Чем ограничена допустимая скорость v_доп (#117, шаг 4): одна из трёх
/// величин, которые ядро сворачивает в min внутри одной формулы.
enum VelocityLimit { pressure, dustNorm, ceiling }

// --- Умолчания и пределы расчёта ---
// Единственный источник значений по всему приложению: слои data/ui/share
// импортируют их из ядра, а не наоборот — ядро остаётся переносимым (#117).

/// Запасная норма скорости фильтрации, м/мин — когда тип пыли не найден
/// в справочнике (Excel Цилиндр_β!D26). Защита от отсутствующих данных,
/// не настройка — наружу не выносится (#117).
const kDustNormFallback = 1.2;

/// Предельная удельная нагрузка по умолчанию, м/мин — расход воздуха на
/// квадратный метр фильтрующей поверхности. Параметр производства,
/// редактируется в настройках; умолчание 1.2 — решение производства, а не
/// разработки (#117, шаг 3).
const kDefaultVelocityCeiling = 1.2;

/// Допустимое сопротивление чистого картриджа ΔP₀ по умолчанию, Па
/// (из паспорта установки; типично 100–250).
const kDefaultDpAllowed = 150.0;

/// Коэффициент использования площади по умолчанию.
/// 0.9 — измерено на двух овальных картриджах (пара k_eff = 0.9 и C = 12
/// из одного замера); для цилиндра прямых данных нет (#36, #117).
const kDefaultKEff = 0.9;

/// Константа конструкции C по умолчанию, Па на м/мин.
/// 12 — измерено на двух овальных картриджах (пара k_eff = 0.9 и C = 12
/// из одного замера); для цилиндра прямых данных нет (#36, #117).
const kDefaultConstructionC = 12.0;

/// Входные параметры расчёта.
///
/// Единицы: размеры — мм, площадь — м², расход — м³/ч,
/// скорость фильтрации — м/мин, сопротивление — Па.
class CalcInputs {
  final FilterShape shape;
  final CalcMode mode;

  /// Полная высота картриджа / конуса по оси, мм.
  final double height;

  /// Наружный диаметр пакета гофр (цилиндр), мм.
  final double? dOut;

  /// Диаметр по корням складок у сердцевины (цилиндр), мм.
  final double? dIn;

  /// Наружный диаметр вверху (конус), мм.
  final double? dOutTop;

  /// Наружный диаметр внизу (конус), мм.
  final double? dOutBottom;

  /// Диаметр по корням складок внизу (конус), мм.
  final double? dInBottom;

  /// Большая ось эллипса, наружная (овал), мм.
  final double? aOut;

  /// Малая ось эллипса, наружная (овал), мм.
  final double? bOut;

  /// Большая ось эллипса по корням складок (овал), мм.
  final double? aIn;

  /// Малая ось эллипса по корням складок (овал), мм.
  final double? bIn;

  /// Измеренный наружный периметр (овал), мм; null/≤0 — считаем по
  /// Раманужану. Строго лучшие данные, чем угаданный тип контура.
  final double? pOutMeasured;

  /// Pleat ratio β = H/W (режим byBeta).
  final double? beta;

  /// Целевая площадь фильтрации, м² (режим byArea).
  final double? targetArea;

  /// Число гофр N, шт (режим byN).
  final int? pleatCount;

  /// Плотность гофр, шт на 10 см (режим byDensity, #94).
  final double? pleatDensity;

  /// Толщина фильтровального полотна, мм (из справочника материалов).
  final double thickness;

  /// Высота крышек суммарная (сверху + снизу), мм.
  /// L — полный габарит, крышки вычитаются.
  final double capsHeight;

  /// Коэффициент использования площади (обычно 0.85–0.95).
  final double kEff;

  /// Минимальный зазор между складками, мм.
  final double gap;

  /// Планируемый расход воздуха, м³/ч (0 — не считать скорость и ΔP₀).
  final double flow;

  /// Режим работы: импульсная продувка / статический.
  final WorkMode workMode;

  /// Норма скорости по типу пыли, м/мин (снимок справочника пыли;
  /// null — тип пыли не найден, подставляется запасная норма
  /// [kDustNormFallback]).
  final double? dustNorm;

  /// Допустимое сопротивление чистого картриджа ΔP₀, Па
  /// (из паспорта установки; типично 100–250).
  final double dpAllowed;

  /// Температура газа, °C (null — не задана, контроль «—»).
  final double? gasTemperature;

  /// Агрессивная среда (да/нет).
  final bool aggressive;

  /// Воздухопроницаемость полотна при 200 Па (P), л/(м²·с)
  /// (из справочника материалов; null/0 — ΔP₀ полотна и v_доп не считаются).
  final double? permeability;

  /// Плотность полотна, г/м² (для массы полотна; null — масса не считается).
  final double? mediaDensity;

  /// Максимальная глубина гофры по материалу H_max, мм.
  final double? hMax;

  /// Рабочая температура материала «до», °C.
  final double? tMax;

  /// Химстойкость материала (null — «—» в справочнике, т.е. «не указано»).
  final bool? chemResistant;

  /// Константа конструкции C, Па на м/мин — одна на всё приложение.
  /// Параметр расчёта; ядро не читает файлы/настройки.
  /// Значение по умолчанию — [kDefaultConstructionC].
  final double constructionC;

  /// Предельная удельная нагрузка (потолок допустимой скорости), м/мин.
  /// Параметр производства (#117, шаг 3); редактируется в настройках, в ядро
  /// приходит готовым значением. Умолчание — [kDefaultVelocityCeiling].
  final double velocityCeiling;

  const CalcInputs({
    required this.shape,
    required this.mode,
    required this.height,
    this.dOut,
    this.dIn,
    this.dOutTop,
    this.dOutBottom,
    this.dInBottom,
    this.aOut,
    this.bOut,
    this.aIn,
    this.bIn,
    this.pOutMeasured,
    this.beta,
    this.targetArea,
    this.pleatCount,
    this.pleatDensity,
    this.thickness = 0.6,
    this.capsHeight = 35,
    this.kEff = kDefaultKEff,
    this.gap = 2.0,
    this.flow = 0,
    this.workMode = WorkMode.pulse,
    this.dustNorm,
    this.dpAllowed = kDefaultDpAllowed,
    this.gasTemperature,
    this.aggressive = false,
    this.permeability,
    this.mediaDensity,
    this.hMax,
    this.tMax,
    this.chemResistant,
    this.constructionC = kDefaultConstructionC,
    this.velocityCeiling = kDefaultVelocityCeiling,
  });
}

/// Результат расчёта. Поля, которые Excel показывает как «—»,
/// здесь равны null; критические ошибки — в [errors].
class CalcResult {
  /// Радиальная глубина складки H = (D_out − D_in)/2, мм.
  final double? pleatHeight;

  /// Рабочая высота полотна (цилиндр) / рабочая образующая (конус), мм.
  final double? workingLength;

  /// Образующая конуса l, мм (только конус).
  final double? coneSlant;

  /// Средний диаметр D_eff, мм (только конус).
  final double? dEff;

  /// Шаг гофры расчётный W, мм.
  final double? pitchCalc;

  /// Число гофр N (округлено вниз), шт.
  final int? pleatCount;

  /// Фактическая плотность гофр на опорном диаметре, шт/10 см (#94).
  /// Заполняется во всех режимах, когда известно N.
  final double? pleatDensityFact;

  /// Опорный диаметр замера плотности, мм (#94): цилиндр — D_out,
  /// конус — D_низ (нижняя крышка, решение заказчика). Справочно, для
  /// UI и отчёта; на шаг/площадь/контроли не влияет (они по D_eff).
  final double? densityRefDiameter;

  /// Наружный периметр контура пакета, мм: цилиндр — π·D_out,
  /// конус — π·D_eff, овал — P_out (измеренный или Раманужан II).
  final double? perimeterOuter;

  /// Внутренний периметр по корням складок, мм: цилиндр — π·D_in,
  /// конус — π·D_in_низ, овал — по Штейнеру P_out − 2πH.
  final double? perimeterInner;

  /// Минимальный радиус кривизны наружного контура, мм (только овал);
  /// у цилиндра и конуса null.
  final double? curvatureRadiusMin;

  /// Фактический шаг гофры при целом N, мм.
  final double? pitchFact;

  /// Фактический β = H/W_факт.
  final double? betaFact;

  /// Длина одной гофры (треугольный профиль), мм.
  final double? pleatLength;

  /// Общая длина гофры, м.
  final double? totalLength;

  /// Площадь фильтрации (прямой режим) / фактическая (обратный), м².
  final double? area;

  /// Отклонение фактической площади от целевой, доля (обратный режим).
  final double? areaDeviation;

  /// Эффективная площадь A × k_eff, м².
  final double? areaEff;

  /// Скорость фильтрации v = Q/(60·A_eff), м/мин.
  final double? filtrationSpeed;

  /// Допустимая скорость v_доп, м/мин — из допуска ΔP₀ и нормы по пыли.
  final double? velocityAllowed;

  /// Кандидат по ΔP₀ (byPressure), м/мин — одна из трёх величин, из которых
  /// v_доп выбирает минимум (#117, шаг 4). null — проницаемость не задана.
  final double? velocityByPressure;

  /// Кандидат по норме пыли, м/мин — применяется только в импульсном режиме;
  /// в статическом null (норма не применяется). При невыбранном типе пыли —
  /// запасная норма [kDustNormFallback] (#117, шаг 4).
  final double? velocityByDustNorm;

  /// Кандидат-потолок: предельная удельная нагрузка, м/мин (#117, шаг 3).
  final double? velocityCeiling;

  /// Что из трёх ограничило v_доп; null — скорость не считается (#117, шаг 4).
  final VelocityLimit? velocityLimit;

  /// ΔP₀ полотна = 200·(v·1000/60)/P, Па.
  final double? pressureDropMedia;

  /// ΔP₀ конструкции = C·v, Па.
  final double? pressureDropConstruction;

  /// ΔP₀ чистого картриджа — итого (полотно + конструкция), Па.
  final double? pressureDropTotal;

  /// Требуемая площадь A_треб = Q/(60·v_доп·k_eff), м².
  final double? areaRequired;

  /// Допустимый расход Q_max = 60·v_доп·A_eff, м³/ч.
  final double? flowMax;

  /// Масса полотна на картридж, кг.
  final double? mediaMass;

  /// Шаг гофры у сердцевины (самое узкое место), мм.
  final double? pitchInner;

  /// Минимально допустимый шаг у сердцевины 2·t + g, мм.
  final double? pitchInnerMin;

  final PleatStatus pleatStatus;

  /// ΔP₀ картриджа vs допустимое.
  final CheckStatus pressureStatus;

  /// v vs v_доп (в статическом режиме всегда ok — лимит по ΔP₀).
  final CheckStatus velocityStatus;

  /// Глубина гофры vs H_max материала.
  final CheckStatus hMaxStatus;

  /// Температура газа vs допустимая для материала.
  final CheckStatus temperatureStatus;

  /// Химстойкость материала при агрессивной среде.
  final CheckStatus chemStatus;

  /// Текстовые ошибки («ОШИБКА: …», «НЕДОСТИЖИМО: …»).
  final List<String> errors;

  /// Предупреждения (не блокируют расчёт, но требуют внимания).
  final List<String> warnings;

  const CalcResult({
    this.pleatHeight,
    this.workingLength,
    this.coneSlant,
    this.dEff,
    this.pitchCalc,
    this.pleatCount,
    this.pleatDensityFact,
    this.densityRefDiameter,
    this.perimeterOuter,
    this.perimeterInner,
    this.curvatureRadiusMin,
    this.pitchFact,
    this.betaFact,
    this.pleatLength,
    this.totalLength,
    this.area,
    this.areaDeviation,
    this.areaEff,
    this.filtrationSpeed,
    this.velocityAllowed,
    this.velocityByPressure,
    this.velocityByDustNorm,
    this.velocityCeiling,
    this.velocityLimit,
    this.pressureDropMedia,
    this.pressureDropConstruction,
    this.pressureDropTotal,
    this.areaRequired,
    this.flowMax,
    this.mediaMass,
    this.pitchInner,
    this.pitchInnerMin,
    this.pleatStatus = PleatStatus.unknown,
    this.pressureStatus = CheckStatus.unknown,
    this.velocityStatus = CheckStatus.unknown,
    this.hMaxStatus = CheckStatus.unknown,
    this.temperatureStatus = CheckStatus.unknown,
    this.chemStatus = CheckStatus.unknown,
    this.errors = const [],
    this.warnings = const [],
  });
}

/// Движок расчёта — статические чистые функции.
class FilterCalculator {
  /// Наружный периметр эллипса по формуле Раманужана II (a, b — полуоси).
  ///
  /// При a == b даёт ровно π·(a + b) = π·D (побитно: h = 0, множитель 1) —
  /// вырожденный овал совпадает с цилиндром по периметру.
  static double ramanujanPerimeter(double a, double b) {
    final t = (a - b) / (a + b);
    final h = t * t;
    return math.pi * (a + b) * (1 + 3 * h / (10 + math.sqrt(4 - 3 * h)));
  }

  /// Внутренний периметр по формуле Штейнера: P_in = P_out − 2πH.
  /// Точна для любого выпуклого контура; внутренняя огибающая пакета
  /// гофр — не эллипс, поэтому Раманужан по aIn/bIn дал бы лишние 0.13 %.
  static double steinerInnerPerimeter(double pOut, double h) =>
      pOut - 2 * math.pi * h;

  /// Минимальный радиус кривизны эллипса ρ_min = (меньшая полуось)² / бо́льшая
  /// полуось (концы большой оси). Контракт осей: a — большая, b — малая.
  ///
  /// Битовая стабильность (#119, часть 2): при a ≥ b выражение обязано
  /// остаться ровно прежним `b * b / a` (те же операнды и порядок), поэтому
  /// вырожденный овал по-прежнему побитно равен цилиндру и не шевелит
  /// engine_oval_degenerate_test. При a == b ветка `lo = b, hi = a`
  /// (условие `a >= b` истинно) — буквально прежнее `b*b/a`. math.min не
  /// используется: он не гарантирует той же расстановки операндов.
  static double minCurvatureRadius(double a, double b) {
    final lo = a >= b ? b : a;
    final hi = a >= b ? a : b;
    return lo * lo / hi;
  }

  /// Основная точка входа: расчёт по входным параметрам.
  ///
  /// Чистая функция: все справочные данные (P, плотность, H_max, t_max,
  /// химстойкость, норма пыли, C) приходят готовым снимком в [CalcInputs].
  static CalcResult calculate(CalcInputs i) {
    final errors = <String>[];
    final warnings = <String>[];

    // --- Базовая валидация размеров (в Excel отсутствует) ---
    // #104: все числовые входы обязаны быть конечными. NaN/±Infinity
    // проходят сравнения «<= 0» молча и взрываются ниже по стеку на
    // floor(); источник нефинитных значений в проде — JSON рабочих
    // файлов («1e999» — валидный JSON, jsonDecode даёт Infinity).
    bool fin(double? v) => v == null || v.isFinite;
    if (!fin(i.height) ||
        !fin(i.dOut) ||
        !fin(i.dIn) ||
        !fin(i.dOutTop) ||
        !fin(i.dOutBottom) ||
        !fin(i.dInBottom) ||
        !fin(i.aOut) ||
        !fin(i.bOut) ||
        !fin(i.aIn) ||
        !fin(i.bIn) ||
        !fin(i.pOutMeasured) ||
        !fin(i.beta) ||
        !fin(i.targetArea) ||
        !fin(i.pleatDensity) ||
        !fin(i.thickness) ||
        !fin(i.capsHeight) ||
        !fin(i.kEff) ||
        !fin(i.gap) ||
        !fin(i.flow) ||
        !fin(i.dustNorm) ||
        !fin(i.dpAllowed) ||
        !fin(i.gasTemperature) ||
        !fin(i.permeability) ||
        !fin(i.mediaDensity) ||
        !fin(i.hMax) ||
        !fin(i.tMax) ||
        !fin(i.constructionC) ||
        !fin(i.velocityCeiling)) {
      errors.add('ОШИБКА: значение вне диапазона конечных чисел');
      return CalcResult(errors: errors, warnings: warnings);
    }
    if (i.height <= 0) {
      errors.add('ОШИБКА: L ≤ 0');
    }
    // Switch без default: новая форма в FilterShape — ошибка компиляции здесь.
    // Отсутствующие диаметры — понятная ошибка расчёта, а не null-check
    // в проде (случай «новая форма отдала все диаметры null», issue #87).
    switch (i.shape) {
      case FilterShape.cylinder:
        if (i.dOut == null || i.dIn == null) {
          errors.add('ОШИБКА: не заданы диаметры цилиндра (D_out, D_in)');
        } else if (i.dOut! <= 0 || i.dIn! <= 0) {
          errors.add('ОШИБКА: диаметры должны быть > 0');
        }
      case FilterShape.cone:
        if (i.dOutTop == null || i.dOutBottom == null || i.dInBottom == null) {
          errors.add(
              'ОШИБКА: не заданы диаметры конуса (D_верх, D_низ, D_in_низ)');
        } else if (i.dOutTop! <= 0 || i.dOutBottom! <= 0 || i.dInBottom! <= 0) {
          errors.add('ОШИБКА: диаметры должны быть > 0');
        }
      case FilterShape.oval:
        if (i.aOut == null || i.bOut == null || i.aIn == null || i.bIn == null) {
          errors.add('ОШИБКА: не заданы размеры овала (A, B, A_in, B_in)');
        } else if (i.aOut! <= 0 ||
            i.bOut! <= 0 ||
            i.aIn! <= 0 ||
            i.bIn! <= 0) {
          errors.add('ОШИБКА: размеры должны быть > 0');
        } else if (i.bOut! > i.aOut!) {
          // A — большая ось, B — малая. Перестановка не ловится проверкой
          // 10 % (обе оси уменьшаются на одну величину) и даёт ρ_min по
          // большому радиусу вместо малого — смыкание в опасную сторону.
          errors.add('ОШИБКА: B больше A — A это большая ось, B малая; '
              'похоже, размеры переставлены местами');
        }
    }
    if (errors.isNotEmpty) {
      return CalcResult(errors: errors, warnings: warnings);
    }

    // --- Геометрия: H, рабочая длина, периметры контура ---
    double? pleatHeight;
    double? workingLength;
    double? coneSlant;
    double? dEff;
    // Периметр наружного контура пакета (по нему считаем шаг/N) и периметр
    // по корням складок (контроль W_in). Для круглых сечений это π·D —
    // значения расчёта не меняются (issue #87: форма-независимое ядро).
    double pOut;
    double pIn;
    // Опорный периметр замера плотности гофр (#94): π·D для круглых
    // сечений, P_out для овала — в плотность входит только как периметр.
    double pRef;
    // Опорный диаметр замера плотности (#94): цилиндр — D_out,
    // конус — D_низ (нижняя крышка). У овала диаметра нет — null
    // (подпись «на наружном контуре» вместо «на ⌀D»).
    double? densityRefDiameter;
    // Минимальный радиус кривизны наружного контура ρ_min (только овал):
    // смыкание эллипса считаем по минимуму W_in_min, а не по среднему pIn/N.
    double? rhoMin;

    // Switch без default: новая форма в FilterShape — ошибка компиляции здесь.
    switch (i.shape) {
      case FilterShape.cylinder:
        final dOut = i.dOut!, dIn = i.dIn!;
        // Excel Цилиндр_β!D29 — без вычета радиальной погрешности (d удалён)
        final h = (dOut - dIn) / 2;
        if (h > 0) {
          pleatHeight = h;
        } else {
          errors.add('ОШИБКА: D_in ≥ D_out');
        }
        // Excel Цилиндр_β!D30 — L за вычетом крышек
        final lw = i.height - i.capsHeight;
        if (lw > 0) {
          workingLength = lw;
        } else {
          errors.add('ОШИБКА: h ≥ L');
        }
        pOut = math.pi * dOut;
        pIn = math.pi * dIn;
        pRef = math.pi * dOut;
        densityRefDiameter = dOut;
      case FilterShape.cone:
        final dTop = i.dOutTop!, dBottom = i.dOutBottom!, dInB = i.dInBottom!;
        // Excel Конус_β!D30
        final h = (dBottom - dInB) / 2;
        if (h > 0) {
          pleatHeight = h;
        } else {
          errors.add('ОШИБКА: D_in_низ ≥ D_низ');
        }
        // Excel Конус_β!D31 — l = √(L² + ((D_низ−D_верх)/2)²)
        coneSlant = math
            .sqrt(i.height * i.height + math.pow((dBottom - dTop) / 2, 2));
        // Excel Конус_β!D32 — l с поправкой на крышки по оси
        if (i.height - i.capsHeight > 0) {
          workingLength = coneSlant * (i.height - i.capsHeight) / i.height;
        } else {
          errors.add('ОШИБКА: h ≥ L');
        }
        // Excel Конус_β!D33 — расчёт ведём по среднему сечению
        dEff = (dTop + dBottom) / 2;
        pOut = math.pi * dEff;
        pIn = math.pi * dInB;
        pRef = math.pi * dBottom;
        densityRefDiameter = dBottom;
      case FilterShape.oval:
        final aOut = i.aOut!, bOut = i.bOut!, aIn = i.aIn!, bIn = i.bIn!;
        // H — из большой оси (как у цилиндра D_out − D_in).
        final h = (aOut - aIn) / 2;
        if (h <= 0) {
          errors.add('ОШИБКА: A_in ≥ A_out');
        } else {
          pleatHeight = h;
          // У овального кольца обе оси уменьшаются на одну и ту же
          // величину (2H). Расхождение больше 10 % от H — артефакт
          // круглого шаблона: магазин печатает «OD 14.4 / ID 11.4»,
          // где «ID» — наружная малая ось (кольцо 38 мм по одной оси и
          // ноль по другой).
          final reduceA = aOut - aIn;
          final reduceB = bOut - bIn;
          if ((reduceA - reduceB).abs() > 0.10 * h) {
            errors.add('ОШИБКА: оси уменьшаются несогласованно '
                '(${reduceA.toStringAsFixed(1)} и ${reduceB.toStringAsFixed(1)} '
                'мм) — похоже, малая ось взята из шаблона круглого '
                'картриджа (OD/ID)');
          }
        }
        final lw = i.height - i.capsHeight;
        if (lw > 0) {
          workingLength = lw;
        } else {
          errors.add('ОШИБКА: h ≥ L');
        }
        final a = aOut / 2, b = bOut / 2;
        // Наружный периметр: измеренный (если задан) или Раманужан II.
        final measured = i.pOutMeasured;
        if (measured != null && measured > 0) {
          pOut = measured;
        } else {
          pOut = ramanujanPerimeter(a, b);
        }
        // Внутренний периметр — Штейнер, а не Раманужан по aIn/bIn.
        pIn = steinerInnerPerimeter(pOut, h);
        pRef = pOut;
        densityRefDiameter = null;
        rhoMin = minCurvatureRadius(a, b);
    }

    // --- Шаг гофры расчётный W ---
    // N, заданное напрямую: входом (byN, #63) или выведенное из плотности
    // (byDensity, #94). Для этих режимов обратный ход ⌊P/(P/N)⌋ на double
    // не всегда возвращает N, поэтому N идёт мимо floor-ступени.
    int? explicitN;
    double? pitchCalc;
    if (i.mode == CalcMode.byBeta) {
      final beta = i.beta;
      if (pleatHeight != null && beta != null && beta > 0) {
        // Excel Цилиндр_β!D31 — W = H / β
        pitchCalc = pleatHeight / beta;
      }
    } else if (i.mode == CalcMode.byArea) {
      final a = i.targetArea;
      if (pleatHeight != null && workingLength != null && a != null && a > 0) {
        // Excel Цилиндр_S!D31 — W = H/√(K²−0.25), K = A·10⁶/(2·L_раб·P_out)
        final k = a * 1000000 / (workingLength * pOut * 2);
        final under = k * k - 0.25;
        if (under <= 0) {
          errors.add('НЕДОСТИЖИМО: увеличьте H или уменьшите A');
        } else {
          pitchCalc = pleatHeight / math.sqrt(under);
        }
      }
    } else if (i.mode == CalcMode.byN) {
      final n = i.pleatCount;
      if (n != null && n < 1) {
        // Текст скопирован из блока floor-ступени ниже (не переписывать).
        errors.add(
            'НЕДОСТИЖИМО: меньше одной гофры на окружности — увеличьте β/площадь или диаметр');
      } else if (pleatHeight != null && n != null && n >= 1) {
        // Excel Цилиндр_β!D33 — в режиме по N расчётный шаг равен фактическому: floor-ступени нет
        explicitN = n;
        pitchCalc = pOut / n;
      }
    } else if (i.mode == CalcMode.byDensity) {
      final d = i.pleatDensity;
      if (pleatHeight != null && d != null && d > 0) {
        // #94: N = round(плотность · π · D_ref / 100), плотность в шт/10 см.
        // Округление к ближайшему: плотность — оценка самого N, а не
        // ограничение «уместить не больше»; отбрасывание вниз давало бы
        // систематическое занижение. Для круглых сечений исходный порядок
        // операндов (d·π)·D_ref сохранён — double не ассоциативен, смена
        // порядка сдвигает ulp (#63); для овала опора — наружный периметр
        // pRef (диаметра нет).
        final nd = densityRefDiameter != null
            ? d * math.pi * densityRefDiameter / 100
            : d * pRef / 100;
        if (!nd.isFinite || nd > 9007199254740992) {
          // Выше 2^53 double не различает соседние целые — round
          // бессмыслен. Понятная ошибка вместо мусорного N (#104).
          errors.add('НЕДОСТИЖИМО: шаг гофры вне диапазона конечных чисел — '
              'уменьшите β/площадь или измените диаметры');
        } else {
          final n = nd.round();
          if (n < 1) {
            // Текст скопирован из блока floor-ступени ниже (не переписывать).
            errors.add(
                'НЕДОСТИЖИМО: меньше одной гофры на окружности — увеличьте β/площадь или диаметр');
          } else {
            // Как в byN: расчётный шаг равен фактическому, floor-ступени нет.
            explicitN = n;
            pitchCalc = pOut / n;
          }
        }
      }
    }

    // --- Число гофр, фактический шаг, β ---
    int? pleatCount;
    double? pitchFact;
    double? betaFact;
    if (pitchCalc != null) {
      // Excel Цилиндр_β!D32 — округлено ВНИЗ до целого; в режимах byN и
      // byDensity число гофр уже известно (explicitN): обратный ход
      // ⌊P/(P/N)⌋ на double не всегда возвращает N.
      // #104: конечный вход может дать нефинитное частное (pitchCalc ≈ 0
      // при экстремальных β/A либо pOut = ∞ при D ≈ 1e308) — понятная
      // ошибка вместо UnsupportedError от floor() на NaN/Infinity.
      final quotient = explicitN?.toDouble() ?? pOut / pitchCalc;
      if (!quotient.isFinite) {
        errors.add('НЕДОСТИЖИМО: шаг гофры вне диапазона конечных чисел — '
            'уменьшите β/площадь или измените диаметры');
      } else {
        final n = explicitN ?? quotient.floor();
        if (n < 1) {
          // В Excel этот случай падает в #DIV/0! — здесь понятное сообщение.
          errors.add(
              'НЕДОСТИЖИМО: меньше одной гофры на окружности — увеличьте β/площадь или диаметр');
        } else {
          pleatCount = n;
          // Excel Цилиндр_β!D33 — фактический шаг при целом N
          pitchFact = pOut / pleatCount;
          // Excel Цилиндр_β!D34
          betaFact = pleatHeight! / pitchFact;
        }
      }
    }

    // --- Плотность гофр (#94): фактическая плотность на опорном
    // периметре — во всех режимах, когда известно N. Опора — pRef
    // (цилиндр π·D_out, конус π·D_низ, овал P_out), НЕ D_eff.
    double? pleatDensityFact;
    if (pleatCount != null) {
      pleatDensityFact = pleatCount * 100 / pRef;
    }

    // --- Длины и площадь ---
    double? pleatLength;
    double? totalLength;
    double? area;
    double? areaDeviation;
    double? areaEff;
    if (pitchFact != null) {
      // Excel Цилиндр_β!D35 — треугольный профиль: 2·√(H²+(W_факт/2)²)
      pleatLength = 2 *
          math.sqrt(pleatHeight! * pleatHeight +
              math.pow(pitchFact / 2, 2));
      // Excel Цилиндр_β!D36 — N × L_pleat
      totalLength = pleatCount! * pleatLength / 1000;
      if (workingLength != null) {
        // Excel Цилиндр_β!D37 — L_раб × L_total
        area = workingLength / 1000 * totalLength;
        if (i.mode == CalcMode.byArea && i.targetArea != null) {
          // Excel Цилиндр_S!D38
          areaDeviation = area / i.targetArea! - 1;
        }
        // Excel Цилиндр_β!D38 — A × k_eff
        areaEff = area * i.kEff;
      }
    }

    // --- Скорость фильтрации ---
    double? filtrationSpeed;
    if (areaEff != null && i.flow > 0) {
      // Excel Цилиндр_β!D39 — справочно; лимит задаёт v_доп
      filtrationSpeed = i.flow / (60 * areaEff);
    }

    // --- Допустимая скорость v_доп ---
    // Excel Цилиндр_β!D26 — импульс: min(по допуску ΔP₀, норма пыли);
    // статика: только ΔP₀; сверху потолок скорости (параметр производства).
    // Тип пыли не найден (dustNorm == null) → подставляем kDustNormFallback.
    // Все три кандидата выдаются наружу полями CalcResult (#117, шаг 4) —
    // UI не пересчитывает их, чтобы не плодить второй источник истины.
    double? velocityAllowed;
    double? velocityByPressure;
    double? velocityByDustNorm;
    double? velocityCeiling;
    VelocityLimit? velocityLimit;
    final p = i.permeability;
    if (p != null && p > 0) {
      velocityByPressure = i.dpAllowed / (200000 / (60 * p) + i.constructionC);
      final dustNormLimit = i.workMode == WorkMode.pulse
          ? (i.dustNorm ?? kDustNormFallback)
          : null;
      velocityByDustNorm = dustNormLimit;
      velocityCeiling = i.velocityCeiling;
      // Минимум по применимым кандидатам — та же последовательность
      // math.min, что и прежде (побитово не меняется).
      var vAllowed = velocityByPressure;
      if (dustNormLimit != null) vAllowed = math.min(vAllowed, dustNormLimit);
      velocityAllowed = math.min(vAllowed, velocityCeiling);
      // Причина: итог это ровно один из кандидатов (результат math.min),
      // сравнение по биту точное. При равенстве приоритет — потолок, затем
      // норма пыли, затем ΔP₀ (потолок — жёсткий предел).
      if (velocityAllowed == velocityCeiling) {
        velocityLimit = VelocityLimit.ceiling;
      } else if (dustNormLimit != null && velocityAllowed == dustNormLimit) {
        velocityLimit = VelocityLimit.dustNorm;
      } else {
        velocityLimit = VelocityLimit.pressure;
      }
    }

    // --- Аддитивная модель сопротивления чистого картриджа ---
    double? pressureDropMedia;
    double? pressureDropConstruction;
    double? pressureDropTotal;
    if (filtrationSpeed != null) {
      if (p != null && p > 0) {
        // Excel Цилиндр_β!D40 — линейно по проницаемости, только ткань
        pressureDropMedia = 200 * (filtrationSpeed * 1000 / 60) / p;
      }
      // Excel Цилиндр_β!D41 — C × v, от материала не зависит
      pressureDropConstruction = i.constructionC * filtrationSpeed;
      if (pressureDropMedia != null) {
        // Excel Цилиндр_β!D42 — ΔP₀ картриджа = полотно + конструкция
        pressureDropTotal = pressureDropMedia + pressureDropConstruction;
      }
    }

    // --- Требуемая площадь и допустимый расход от v_доп ---
    double? areaRequired;
    double? flowMax;
    if (i.flow > 0 && velocityAllowed != null && velocityAllowed > 0) {
      // Excel Цилиндр_β!D43 — Q/(60·v_доп·k_eff)
      areaRequired = i.flow / (60 * velocityAllowed * i.kEff);
    }
    if (areaEff != null && velocityAllowed != null && velocityAllowed > 0) {
      // Excel Цилиндр_β!D44 — 60·v_доп·A_eff
      flowMax = 60 * velocityAllowed * areaEff;
    }

    // --- Масса полотна ---
    double? mediaMass;
    if (area != null && i.mediaDensity != null) {
      // Excel Цилиндр_β!D45 — плотность × площадь A
      mediaMass = i.mediaDensity! * area / 1000;
    }

    // --- Контроль смыкания складок у сердцевины ---
    double? pitchInner;
    double? pitchInnerMin;
    var pleatStatus = PleatStatus.unknown;
    if (pleatCount != null) {
      // Excel Цилиндр_β!D48 — 2·t + g
      pitchInnerMin = 2 * i.thickness + i.gap;
      // Шаг у сердцевины — самое узкое место. Для круга (цилиндр/конус)
      // это pIn/N — шаг у корня везде одинаков (у конуса низ — минимум).
      // Для эллипса pIn/N — среднее, на 15 % оптимистичнее минимума:
      // W_in_min = W_факт·(ρ_min − H)/ρ_min, где ρ_min = b²/a (концы
      // большой оси). Для цилиндра/конуса ветка не срабатывает (rhoMin
      // null) — выражение остаётся побитно прежним.
      pitchInner = (rhoMin != null && rhoMin.isFinite)
          ? pitchFact! * (rhoMin - pleatHeight!) / rhoMin
          : pIn / pleatCount;
      // Excel Цилиндр_β!D49
      pleatStatus =
          pitchInner >= pitchInnerMin ? PleatStatus.ok : PleatStatus.warning;
    }

    // --- Контроли применимости (не блокируют расчёт, в errors не попадают) ---
    // Excel Цилиндр_β!D53 — ΔP₀ картриджа vs допустимое
    final pressureStatus = pressureDropTotal == null
        ? CheckStatus.unknown
        : (pressureDropTotal <= i.dpAllowed
            ? CheckStatus.ok
            : CheckStatus.notApplicable); // «ПЕРЕГРУЗ»
    // Excel Цилиндр_β!D54 — в статике скорость не лимитируется
    final velocityStatus = i.workMode == WorkMode.static_
        ? CheckStatus.ok
        : (filtrationSpeed == null || velocityAllowed == null
            ? CheckStatus.unknown
            : (filtrationSpeed <= velocityAllowed
                ? CheckStatus.ok
                : CheckStatus.notApplicable));
    // Excel Цилиндр_β!D50 — глубина гофры vs H_max материала
    final hMaxStatus = (pleatHeight == null || i.hMax == null)
        ? CheckStatus.unknown
        : (pleatHeight <= i.hMax! ? CheckStatus.ok : CheckStatus.warning);
    // Excel Цилиндр_β!D51 — температура газа vs допустимая для материала
    final temperatureStatus = (i.gasTemperature == null || i.tMax == null)
        ? CheckStatus.unknown
        : (i.gasTemperature! <= i.tMax!
            ? CheckStatus.ok
            : CheckStatus.notApplicable);
    // Excel Цилиндр_β!D52 — намеренное расхождение с Excel: «—» в
    // справочнике означает «не указано» (unknown), а не «НЕ ПРИМЕНИМ»
    final chemStatus = !i.aggressive
        ? CheckStatus.ok
        : (i.chemResistant == null
            ? CheckStatus.unknown
            : (i.chemResistant! ? CheckStatus.ok : CheckStatus.notApplicable));

    return CalcResult(
      pleatHeight: pleatHeight,
      workingLength: workingLength,
      coneSlant: coneSlant,
      dEff: dEff,
      pitchCalc: pitchCalc,
      pleatCount: pleatCount,
      pleatDensityFact: pleatDensityFact,
      densityRefDiameter: densityRefDiameter,
      perimeterOuter: pOut,
      perimeterInner: pIn,
      curvatureRadiusMin: rhoMin,
      pitchFact: pitchFact,
      betaFact: betaFact,
      pleatLength: pleatLength,
      totalLength: totalLength,
      area: area,
      areaDeviation: areaDeviation,
      areaEff: areaEff,
      filtrationSpeed: filtrationSpeed,
      velocityAllowed: velocityAllowed,
      velocityByPressure: velocityByPressure,
      velocityByDustNorm: velocityByDustNorm,
      velocityCeiling: velocityCeiling,
      velocityLimit: velocityLimit,
      pressureDropMedia: pressureDropMedia,
      pressureDropConstruction: pressureDropConstruction,
      pressureDropTotal: pressureDropTotal,
      areaRequired: areaRequired,
      flowMax: flowMax,
      mediaMass: mediaMass,
      pitchInner: pitchInner,
      pitchInnerMin: pitchInnerMin,
      pleatStatus: pleatStatus,
      pressureStatus: pressureStatus,
      velocityStatus: velocityStatus,
      hMaxStatus: hMaxStatus,
      temperatureStatus: temperatureStatus,
      chemStatus: chemStatus,
      errors: errors,
      warnings: warnings,
    );
  }
}
