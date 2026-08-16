/// Расчётное ядро «Калькулятора картриджных фильтров» v4.2.
///
/// Точный порт формул из «Калькулятор фильтров 4.2.xlsx»:
/// 4 режима — Цилиндр_β, Цилиндр_S, Конус_β, Конус_S.
library;

import 'dart:math' as math;

/// Форма картриджа.
enum FilterShape { cylinder, cone }

/// Режим расчёта: прямой (по β) или обратный (по целевой площади).
enum CalcMode { byBeta, byArea }

/// Статус скорости фильтрации: норма / допустимо / перегруз.
enum SpeedStatus { none, normal, acceptable, overload }

/// Статус гофрировки (контроль смыкания складок у сердцевины).
enum PleatStatus { unknown, ok, warning }

/// Входные параметры расчёта.
///
/// Единицы: размеры — мм, площадь — м², расход — м³/ч,
/// скорость фильтрации — м/мин.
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

  /// Pleat ratio β = H/W (режим byBeta).
  final double? beta;

  /// Целевая площадь фильтрации, м² (режим byArea).
  final double? targetArea;

  /// Толщина фильтровального полотна, мм (типово 0.5–0.7).
  final double thickness;

  /// Радиальная погрешность: уменьшает глубину гофры, мм.
  final double radialTolerance;

  /// Высота крышек суммарная (сверху + снизу), мм.
  final double capsHeight;

  /// Коэффициент использования площади (обычно 0.85–0.95).
  final double kEff;

  /// Минимальный зазор между складками, мм.
  final double gap;

  /// Планируемый расход воздуха, м³/ч (0 — не считать скорость).
  final double flow;

  /// Целевая скорость фильтрации, м/мин (ориентир 0.8–1.2).
  final double vTarget;

  /// Предельная скорость фильтрации, м/мин (≥ vTarget).
  final double vMax;

  const CalcInputs({
    required this.shape,
    required this.mode,
    required this.height,
    this.dOut,
    this.dIn,
    this.dOutTop,
    this.dOutBottom,
    this.dInBottom,
    this.beta,
    this.targetArea,
    this.thickness = 0.6,
    this.radialTolerance = 0,
    this.capsHeight = 0,
    this.kEff = 1.0,
    this.gap = 2.0,
    this.flow = 0,
    this.vTarget = 1.0,
    this.vMax = 1.3,
  });
}

/// Результат расчёта. Поля, которые Excel показывает как «—»,
/// здесь равны null; критические ошибки — в [errors].
class CalcResult {
  /// Радиальная глубина складки за вычетом d, мм.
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

  /// Требуемая площадь под расход Q при v_цел, м².
  final double? areaRequired;

  /// Допустимый расход 60·v_цел·A_eff, м³/ч.
  final double? flowMax;

  /// Шаг гофры у сердцевины (самое узкое место), мм.
  final double? pitchInner;

  /// Минимально допустимый шаг у сердцевины 2·t + g, мм.
  final double? pitchInnerMin;

  final SpeedStatus speedStatus;
  final PleatStatus pleatStatus;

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
    this.pitchFact,
    this.betaFact,
    this.pleatLength,
    this.totalLength,
    this.area,
    this.areaDeviation,
    this.areaEff,
    this.filtrationSpeed,
    this.areaRequired,
    this.flowMax,
    this.pitchInner,
    this.pitchInnerMin,
    this.speedStatus = SpeedStatus.none,
    this.pleatStatus = PleatStatus.unknown,
    this.errors = const [],
    this.warnings = const [],
  });
}

/// Движок расчёта — статические чистые функции.
class FilterCalculator {
  /// Основная точка входа: расчёт по входным параметрам.
  static CalcResult calculate(CalcInputs i) {
    final errors = <String>[];
    final warnings = <String>[];

    // --- Базовая валидация размеров (в Excel отсутствует) ---
    if (i.height <= 0) {
      errors.add('ОШИБКА: L ≤ 0');
    }
    if (i.shape == FilterShape.cylinder) {
      if (i.dOut! <= 0 || i.dIn! <= 0) {
        errors.add('ОШИБКА: диаметры должны быть > 0');
      }
    } else {
      if (i.dOutTop! <= 0 || i.dOutBottom! <= 0 || i.dInBottom! <= 0) {
        errors.add('ОШИБКА: диаметры должны быть > 0');
      }
    }
    if (i.vMax < i.vTarget) {
      warnings.add('v_макс < v_цел: предельная скорость должна быть ≥ целевой');
    }
    if (errors.isNotEmpty) {
      return CalcResult(errors: errors, warnings: warnings);
    }

    // --- Геометрия: H, рабочая длина, расчётный диаметр ---
    double? pleatHeight;
    double? workingLength;
    double? coneSlant;
    double? dEff;
    double dCalc; // диаметр, по которому считаем шаг/N
    double dInner; // диаметр у сердцевины (контроль W_in)

    if (i.shape == FilterShape.cylinder) {
      final dOut = i.dOut!, dIn = i.dIn!;
      final h = (dOut - dIn) / 2 - i.radialTolerance;
      if (h > 0) {
        pleatHeight = h;
      } else {
        errors.add('ОШИБКА: d ≥ (D_out−D_in)/2');
      }
      final lw = i.height - i.capsHeight;
      if (lw > 0) {
        workingLength = lw;
      } else {
        errors.add('ОШИБКА: h ≥ L');
      }
      dCalc = dOut;
      dInner = dIn;
    } else {
      final dTop = i.dOutTop!, dBottom = i.dOutBottom!, dInB = i.dInBottom!;
      final h = (dBottom - dInB) / 2 - i.radialTolerance;
      if (h > 0) {
        pleatHeight = h;
      } else {
        errors.add('ОШИБКА: d ≥ (D_низ−D_in_низ)/2');
      }
      coneSlant = math
          .sqrt(i.height * i.height + math.pow((dBottom - dTop) / 2, 2));
      if (i.height - i.capsHeight > 0) {
        workingLength = coneSlant * (i.height - i.capsHeight) / i.height;
      } else {
        errors.add('ОШИБКА: h ≥ L');
      }
      dEff = (dTop + dBottom) / 2;
      dCalc = dEff;
      dInner = dInB;
    }

    // --- Шаг гофры расчётный W ---
    double? pitchCalc;
    if (i.mode == CalcMode.byBeta) {
      final beta = i.beta;
      if (pleatHeight != null && beta != null && beta > 0) {
        pitchCalc = pleatHeight / beta;
      }
    } else {
      final a = i.targetArea;
      if (pleatHeight != null && workingLength != null && a != null && a > 0) {
        final k = a * 1000000 / (workingLength * math.pi * dCalc * 2);
        final under = k * k - 0.25;
        if (under <= 0) {
          errors.add('НЕДОСТИЖИМО: увеличьте H или уменьшите A');
        } else {
          pitchCalc = pleatHeight / math.sqrt(under);
        }
      }
    }

    // --- Число гофр, фактический шаг, β ---
    int? pleatCount;
    double? pitchFact;
    double? betaFact;
    if (pitchCalc != null) {
      final n = (math.pi * dCalc / pitchCalc).floor();
      if (n < 1) {
        // В Excel этот случай падает в #DIV/0! — здесь понятное сообщение.
        errors.add(
            'НЕДОСТИЖИМО: меньше одной гофры на окружности — увеличьте β/площадь или диаметр');
      } else {
        pleatCount = n;
        pitchFact = math.pi * dCalc / pleatCount;
        betaFact = pleatHeight! / pitchFact;
      }
    }

    // --- Длины и площадь ---
    double? pleatLength;
    double? totalLength;
    double? area;
    double? areaDeviation;
    double? areaEff;
    if (pitchFact != null) {
      pleatLength = 2 *
          math.sqrt(pleatHeight! * pleatHeight +
              math.pow(pitchFact / 2, 2));
      totalLength = pleatCount! * pleatLength / 1000;
      if (workingLength != null) {
        area = workingLength / 1000 * totalLength;
        if (i.mode == CalcMode.byArea && i.targetArea != null) {
          areaDeviation = area / i.targetArea! - 1;
        }
        areaEff = area * i.kEff;
      }
    }

    // --- Скорость фильтрации и производительность ---
    double? filtrationSpeed;
    double? areaRequired;
    double? flowMax;
    var speedStatus = SpeedStatus.none;
    if (areaEff != null && i.flow > 0) {
      filtrationSpeed = i.flow / (60 * areaEff);
      if (filtrationSpeed <= i.vTarget) {
        speedStatus = SpeedStatus.normal;
      } else if (filtrationSpeed <= i.vMax) {
        speedStatus = SpeedStatus.acceptable;
      } else {
        speedStatus = SpeedStatus.overload;
      }
    }
    if (i.flow > 0 && i.vTarget > 0) {
      areaRequired = i.flow / (60 * i.vTarget);
    }
    if (areaEff != null && i.vTarget > 0) {
      flowMax = 60 * i.vTarget * areaEff;
    }

    // --- Контроль смыкания складок у сердцевины ---
    double? pitchInner;
    double? pitchInnerMin;
    var pleatStatus = PleatStatus.unknown;
    if (pleatCount != null) {
      pitchInner = math.pi * dInner / pleatCount;
      pitchInnerMin = 2 * i.thickness + i.gap;
      pleatStatus =
          pitchInner >= pitchInnerMin ? PleatStatus.ok : PleatStatus.warning;
    }

    return CalcResult(
      pleatHeight: pleatHeight,
      workingLength: workingLength,
      coneSlant: coneSlant,
      dEff: dEff,
      pitchCalc: pitchCalc,
      pleatCount: pleatCount,
      pitchFact: pitchFact,
      betaFact: betaFact,
      pleatLength: pleatLength,
      totalLength: totalLength,
      area: area,
      areaDeviation: areaDeviation,
      areaEff: areaEff,
      filtrationSpeed: filtrationSpeed,
      areaRequired: areaRequired,
      flowMax: flowMax,
      pitchInner: pitchInner,
      pitchInnerMin: pitchInnerMin,
      speedStatus: speedStatus,
      pleatStatus: pleatStatus,
      errors: errors,
      warnings: warnings,
    );
  }
}
