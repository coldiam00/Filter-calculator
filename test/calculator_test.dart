import 'package:filter_calculator/engine/calculator.dart';
import 'package:flutter_test/flutter_test.dart';

/// Эталонные значения — из «Калькулятор фильтров 4.11.xlsx»
/// (вычисленные значения ячеек при входных данных по умолчанию).
///
/// Ядро 2.0: h по умолчанию 35, d удалён, v_цел/v_макс заменены
/// моделью v_доп (допуск ΔP₀ + норма пыли). Общие условия эталонов:
/// k_eff = 1, g = 2, h = 35, C = 135, допустимое ΔP₀ = 150 Па.
///
/// Материалы (снимок справочника): М704 — P=215, t=0.46, плотность 180,
/// H_max=70; GF0913 — P=107, t=0.9, плотность 135, H_max=70.
void main() {
  const eps = 1e-9;

  group('Цилиндр_β (прямой режим)', () {
    final r = FilterCalculator.calculate(const CalcInputs(
      shape: FilterShape.cylinder,
      mode: CalcMode.byBeta,
      height: 600,
      dOut: 400,
      dIn: 260,
      beta: 7,
      thickness: 0.6,
      kEff: 1,
      gap: 2,
      flow: 3000,
    ));

    test('геометрия', () {
      expect(r.pleatHeight, closeTo(70, eps));
      expect(r.workingLength, closeTo(565, eps)); // h = 35: L_раб = 600 − 35
      expect(r.pitchCalc, closeTo(10, eps));
      expect(r.pleatCount, 125);
      expect(r.pitchFact, closeTo(10.053096491487338, eps));
      expect(r.betaFact, closeTo(6.963028760270421, eps));
      expect(r.pleatLength, closeTo(140.36048143643265, eps));
      expect(r.totalLength, closeTo(17.54506017955408, eps));
    });

    test('площадь и скорость', () {
      expect(r.area, closeTo(9.912959001448055, eps));
      expect(r.areaEff, closeTo(9.912959001448055, eps));
      expect(r.filtrationSpeed, closeTo(5.043902632170289, eps));
      // Без материала (P не задан) v_доп = «—» → A_треб и Q_max не считаются
      expect(r.velocityAllowed, isNull);
      expect(r.areaRequired, isNull);
      expect(r.flowMax, isNull);
      expect(r.velocityStatus, CheckStatus.unknown);
    });

    test('контроль', () {
      expect(r.pitchInner, closeTo(6.534512719466769, eps));
      expect(r.pitchInnerMin, closeTo(3.2, eps));
      expect(r.pleatStatus, PleatStatus.ok);
      expect(r.errors, isEmpty);
    });
  });

  group('Цилиндр_S (обратный режим)', () {
    final r = FilterCalculator.calculate(const CalcInputs(
      shape: FilterShape.cylinder,
      mode: CalcMode.byArea,
      height: 660,
      dOut: 350,
      dIn: 260,
      targetArea: 10,
      thickness: 0.6,
      kEff: 1,
      gap: 2,
      flow: 800,
    ));

    test('геометрия', () {
      expect(r.pleatHeight, closeTo(45, eps));
      expect(r.workingLength, closeTo(625, eps)); // h = 35
      expect(r.pitchCalc, closeTo(6.199667633627147, eps));
      expect(r.pleatCount, 177);
      expect(r.pitchFact, closeTo(6.212188863030664, eps));
      expect(r.betaFact, closeTo(7.2438235527254085, eps));
      expect(r.pleatLength, closeTo(90.21414129985367, eps));
      expect(r.totalLength, closeTo(15.967903010074098, eps));
    });

    test('площадь и скорость', () {
      expect(r.area, closeTo(9.979939381296312, eps));
      expect(r.areaDeviation, closeTo(-0.0020060618703687805, eps));
      expect(r.filtrationSpeed, closeTo(1.336013458991716, eps));
      expect(r.areaRequired, isNull); // нет P → нет v_доп
      expect(r.flowMax, isNull);
    });

    test('контроль', () {
      expect(r.pitchInner, closeTo(4.614768869679922, eps));
      expect(r.pleatStatus, PleatStatus.ok);
      expect(r.errors, isEmpty);
    });
  });

  group('Конус_β (прямой режим)', () {
    final r = FilterCalculator.calculate(const CalcInputs(
      shape: FilterShape.cone,
      mode: CalcMode.byBeta,
      height: 1000,
      dOutTop: 338,
      dOutBottom: 225,
      dInBottom: 135.47,
      beta: 3,
      thickness: 0.6,
      kEff: 1,
      gap: 2,
      flow: 300,
    ));

    test('геометрия', () {
      expect(r.pleatHeight, closeTo(44.765, eps));
      expect(r.coneSlant, closeTo(1001.5948532216008, eps));
      expect(r.workingLength, closeTo(966.5390333588448, eps)); // h = 35
      expect(r.dEff, closeTo(281.5, eps));
      expect(r.pitchCalc, closeTo(14.921666666666667, eps));
      expect(r.pleatCount, 59);
      expect(r.pitchFact, closeTo(14.989124270941131, eps));
      expect(r.betaFact, closeTo(2.986498690039169, eps));
      expect(r.pleatLength, closeTo(90.77606923859237, eps));
      expect(r.totalLength, closeTo(5.3557880850769495, eps));
    });

    test('площадь и скорость', () {
      expect(r.area, closeTo(5.176578238625093, eps));
      expect(r.filtrationSpeed, closeTo(0.9658890041866744, eps));
      expect(r.areaRequired, isNull); // нет P → нет v_доп
      expect(r.flowMax, isNull);
    });

    test('контроль', () {
      expect(r.pitchInner, closeTo(7.2134162166408355, eps));
      expect(r.pleatStatus, PleatStatus.ok);
      expect(r.errors, isEmpty);
    });
  });

  group('Конус_S (обратный режим)', () {
    final r = FilterCalculator.calculate(const CalcInputs(
      shape: FilterShape.cone,
      mode: CalcMode.byArea,
      height: 1000,
      dOutTop: 338,
      dOutBottom: 225,
      dInBottom: 135.47,
      targetArea: 5.39,
      thickness: 0.6,
      kEff: 1,
      gap: 2,
      flow: 350,
    ));

    test('геометрия и площадь', () {
      expect(r.pitchCalc, closeTo(14.37998160249923, eps));
      expect(r.pleatCount, 61);
      expect(r.area, closeTo(5.347347395907116, eps));
      expect(r.areaDeviation, closeTo(-0.007913284618345728, eps));
      expect(r.filtrationSpeed, closeTo(1.0908835543017448, eps));
      expect(r.areaRequired, isNull); // нет P → нет v_доп
      expect(r.flowMax, isNull);
    });

    test('контроль', () {
      expect(r.pitchInner, closeTo(6.976910766914906, eps));
      expect(r.pleatStatus, PleatStatus.ok);
      expect(r.errors, isEmpty);
    });
  });

  // --- Эталоны Excel 4.11: модель сопротивления и v_доп ---

  group('Эталон Цилиндр_β 4.11 (М704, импульсный, «Порошковая окраска»)', () {
    final r = FilterCalculator.calculate(const CalcInputs(
      shape: FilterShape.cylinder,
      mode: CalcMode.byBeta,
      height: 600,
      dOut: 400,
      dIn: 260,
      beta: 7,
      thickness: 0.46,
      capsHeight: 35,
      kEff: 1,
      gap: 2,
      flow: 600,
      workMode: WorkMode.pulse,
      dustNorm: 1.0,
      dpAllowed: 150,
      permeability: 215,
      mediaDensity: 180,
      hMax: 70,
      constructionC: 135,
    ));

    test('геометрия и площадь', () {
      expect(r.pleatHeight, closeTo(70.0, eps));
      expect(r.workingLength, closeTo(565.0, eps));
      expect(r.pitchCalc, closeTo(10.0, eps));
      expect(r.pleatCount, 125);
      expect(r.pitchFact, closeTo(10.053096491487338, eps));
      expect(r.betaFact, closeTo(6.963028760270421, eps));
      expect(r.pleatLength, closeTo(140.36048143643265, eps));
      expect(r.totalLength, closeTo(17.54506017955408, eps));
      expect(r.area, closeTo(9.912959001448055, eps));
      expect(r.filtrationSpeed, closeTo(1.0087805264340577, eps));
    });

    test('сопротивление и v_доп', () {
      expect(r.pressureDropMedia, closeTo(15.640008161768336, eps));
      expect(r.pressureDropConstruction, closeTo(136.1853710685978, eps));
      expect(r.pressureDropTotal, closeTo(151.82537923036614, eps));
      expect(r.velocityAllowed, closeTo(0.9966520731393252, eps));
      expect(r.areaRequired, closeTo(10.03359173126615, eps));
      expect(r.flowMax, closeTo(592.7862683843003, eps));
      expect(r.mediaMass, closeTo(1.78433262026065, eps));
    });

    test('контроль', () {
      expect(r.pitchInner, closeTo(6.534512719466769, eps));
      expect(r.pitchInnerMin, closeTo(2.92, eps));
      expect(r.pleatStatus, PleatStatus.ok);
      // 151.83 > 150 → ПЕРЕГРУЗ; 1.0088 > 0.9967 → ПЕРЕГРУЗ (импульс)
      expect(r.pressureStatus, CheckStatus.notApplicable);
      expect(r.velocityStatus, CheckStatus.notApplicable);
      expect(r.hMaxStatus, CheckStatus.ok); // 70 ≤ 70
      expect(r.temperatureStatus, CheckStatus.unknown); // газ не задан
      expect(r.chemStatus, CheckStatus.ok); // среда не агрессивная
      expect(r.errors, isEmpty); // статусы не блокируют расчёт
    });
  });

  group('Эталон Цилиндр_S 4.11 (М704, импульсный, «Порошковая окраска»)', () {
    final r = FilterCalculator.calculate(const CalcInputs(
      shape: FilterShape.cylinder,
      mode: CalcMode.byArea,
      height: 660,
      dOut: 350,
      dIn: 260,
      targetArea: 10,
      thickness: 0.46,
      capsHeight: 35,
      kEff: 1,
      gap: 2,
      flow: 800,
      workMode: WorkMode.pulse,
      dustNorm: 1.0,
      dpAllowed: 150,
      permeability: 215,
      mediaDensity: 180,
      hMax: 70,
      constructionC: 135,
    ));

    test('геометрия и площадь', () {
      expect(r.pleatHeight, closeTo(45.0, eps));
      expect(r.workingLength, closeTo(625.0, eps));
      expect(r.pitchCalc, closeTo(6.199667633627147, eps));
      expect(r.pleatCount, 177);
      expect(r.area, closeTo(9.979939381296312, eps));
      expect(r.filtrationSpeed, closeTo(1.336013458991716, eps));
    });

    test('сопротивление и v_доп', () {
      expect(r.pressureDropTotal, closeTo(201.07520392499353, eps));
      expect(r.velocityAllowed, closeTo(0.9966520731393252, eps));
      expect(r.pressureStatus, CheckStatus.notApplicable);
      expect(r.velocityStatus, CheckStatus.notApplicable);
      expect(r.errors, isEmpty);
    });
  });

  group('Эталон Конус_β 4.11 (GF0913, статический)', () {
    final r = FilterCalculator.calculate(const CalcInputs(
      shape: FilterShape.cone,
      mode: CalcMode.byBeta,
      height: 1000,
      dOutTop: 338,
      dOutBottom: 225,
      dInBottom: 135.47,
      beta: 3,
      thickness: 0.9,
      capsHeight: 35,
      kEff: 1,
      gap: 2,
      flow: 300,
      workMode: WorkMode.static_,
      dpAllowed: 150,
      permeability: 107,
      mediaDensity: 135,
      hMax: 70,
      constructionC: 135,
    ));

    test('геометрия и площадь', () {
      expect(r.pleatHeight, closeTo(44.765, eps));
      expect(r.workingLength, closeTo(966.5390333588448, eps));
      expect(r.pitchCalc, closeTo(14.921666666666667, eps));
      expect(r.pleatCount, 59);
      expect(r.area, closeTo(5.176578238625093, eps));
      expect(r.filtrationSpeed, closeTo(0.9658890041866744, eps));
    });

    test('сопротивление и v_доп', () {
      expect(r.pressureDropMedia, closeTo(30.090000130425995, eps));
      expect(r.pressureDropConstruction, closeTo(130.39501556520105, eps));
      expect(r.pressureDropTotal, closeTo(160.48501569562706, eps));
      expect(r.velocityAllowed, closeTo(0.9027842879910003, eps));
      expect(r.areaRequired, closeTo(5.538421599169262, eps));
    });

    test('контроль', () {
      // Статика: скорость не лимитируется, хотя v > v_доп
      expect(r.velocityStatus, CheckStatus.ok);
      expect(r.pressureStatus, CheckStatus.notApplicable); // 160.49 > 150
      expect(r.hMaxStatus, CheckStatus.ok); // 44.765 ≤ 70
      expect(r.errors, isEmpty);
    });
  });

  group('Эталон Конус_S 4.11 (GF0913, статический)', () {
    final r = FilterCalculator.calculate(const CalcInputs(
      shape: FilterShape.cone,
      mode: CalcMode.byArea,
      height: 1000,
      dOutTop: 338,
      dOutBottom: 225,
      dInBottom: 135.47,
      targetArea: 5.39,
      thickness: 0.9,
      capsHeight: 35,
      kEff: 1,
      gap: 2,
      flow: 350,
      workMode: WorkMode.static_,
      dpAllowed: 150,
      permeability: 107,
      mediaDensity: 135,
      hMax: 70,
      constructionC: 135,
    ));

    test('геометрия и площадь', () {
      expect(r.pitchCalc, closeTo(14.37998160249923, eps));
      expect(r.pleatCount, 61);
      expect(r.area, closeTo(5.347347395907116, eps));
      expect(r.filtrationSpeed, closeTo(1.0908835543017448, eps));
    });

    test('сопротивление и v_доп', () {
      expect(r.pressureDropTotal, closeTo(181.25319117969957, eps));
      expect(r.velocityAllowed, closeTo(0.9027842879910003, eps));
      expect(r.velocityStatus, CheckStatus.ok); // статика
      expect(r.pressureStatus, CheckStatus.notApplicable);
      expect(r.errors, isEmpty);
    });
  });

  // --- Модель v_доп и контроли: режимы и краевые случаи ---

  group('Модель v_доп', () {
    CalcResult vDop({
      WorkMode mode = WorkMode.pulse,
      double? dustNorm = 1.0,
      double dpAllowed = 150,
      double p = 215,
    }) =>
        FilterCalculator.calculate(CalcInputs(
          shape: FilterShape.cylinder,
          mode: CalcMode.byBeta,
          height: 600,
          dOut: 400,
          dIn: 260,
          beta: 7,
          flow: 600,
          workMode: mode,
          dustNorm: dustNorm,
          dpAllowed: dpAllowed,
          permeability: p,
          constructionC: 135,
        ));

    test('импульс: min(byPressure, норма пыли)', () {
      // byPressure = 0.9967 < 1.0 → лимит по ΔP₀
      expect(vDop().velocityAllowed, closeTo(0.9966520731393252, eps));
      // норма пыли ниже byPressure → лимит по пыли
      expect(vDop(dustNorm: 0.5).velocityAllowed, closeTo(0.5, eps));
    });

    test('импульс: тип пыли не найден → подставляется 1.2, а не снятие лимита',
        () {
      expect(vDop(dustNorm: null).velocityAllowed,
          closeTo(0.9966520731393252, eps));
    });

    test('потолок 1.2 м/мин', () {
      // byPressure = 2.6577 → потолок
      expect(vDop(dustNorm: null, dpAllowed: 400).velocityAllowed,
          closeTo(1.2, eps));
    });

    test('статика: норма пыли игнорируется, только допуск ΔP₀', () {
      expect(
          vDop(mode: WorkMode.static_, dustNorm: 0.5).velocityAllowed,
          closeTo(0.9966520731393252, eps));
    });

    test('P не задан или 0 → v_доп = «—», без ошибок', () {
      expect(vDop(p: 0).velocityAllowed, isNull);
      expect(vDop(p: 0).errors, isEmpty);
    });
  });

  group('Контроли применимости', () {
    const base = CalcInputs(
      shape: FilterShape.cylinder,
      mode: CalcMode.byBeta,
      height: 600,
      dOut: 400,
      dIn: 260,
      beta: 7,
      thickness: 0.46,
      flow: 600,
      workMode: WorkMode.pulse,
      dustNorm: 1.0,
      permeability: 215,
      hMax: 70,
      tMax: 80,
    );

    test('ΔP₀ ≤ допустимого → ok', () {
      // Малый расход: v = 0.084 → ΔP₀ ≈ 12.7 < 150
      final r = FilterCalculator.calculate(CalcInputs(
        shape: base.shape,
        mode: base.mode,
        height: base.height,
        dOut: base.dOut,
        dIn: base.dIn,
        beta: base.beta,
        thickness: base.thickness,
        flow: 50,
        workMode: base.workMode,
        dustNorm: base.dustNorm,
        permeability: base.permeability,
      ));
      expect(r.pressureStatus, CheckStatus.ok);
      expect(r.velocityStatus, CheckStatus.ok);
      expect(r.errors, isEmpty);
    });

    test('глубина гофры vs H_max', () {
      expect(FilterCalculator.calculate(base).hMaxStatus, CheckStatus.ok);
      expect(
          FilterCalculator.calculate(CalcInputs(
            shape: base.shape,
            mode: base.mode,
            height: base.height,
            dOut: base.dOut,
            dIn: base.dIn,
            beta: base.beta,
            hMax: 50, // H = 70 > 50
          )).hMaxStatus,
          CheckStatus.warning);
      expect(
          FilterCalculator.calculate(CalcInputs(
            shape: base.shape,
            mode: base.mode,
            height: base.height,
            dOut: base.dOut,
            dIn: base.dIn,
            beta: base.beta,
          )).hMaxStatus,
          CheckStatus.unknown); // H_max не задан
    });

    test('температура газа', () {
      expect(base.gasTemperature, isNull);
      expect(FilterCalculator.calculate(base).temperatureStatus,
          CheckStatus.unknown); // газ не задан
      CalcInputs withGas(double t) => CalcInputs(
            shape: base.shape,
            mode: base.mode,
            height: base.height,
            dOut: base.dOut,
            dIn: base.dIn,
            beta: base.beta,
            gasTemperature: t,
            tMax: 80,
          );
      expect(
          FilterCalculator.calculate(withGas(60)).temperatureStatus,
          CheckStatus.ok);
      expect(
          FilterCalculator.calculate(withGas(120)).temperatureStatus,
          CheckStatus.notApplicable);
      // tMax не задан → «—»
      expect(
          FilterCalculator.calculate(CalcInputs(
            shape: base.shape,
            mode: base.mode,
            height: base.height,
            dOut: base.dOut,
            dIn: base.dIn,
            beta: base.beta,
            gasTemperature: 60,
          )).temperatureStatus,
          CheckStatus.unknown);
    });

    test('химстойкость', () {
      CalcInputs chem({required bool aggressive, bool? resistant}) =>
          CalcInputs(
            shape: base.shape,
            mode: base.mode,
            height: base.height,
            dOut: base.dOut,
            dIn: base.dIn,
            beta: base.beta,
            aggressive: aggressive,
            chemResistant: resistant,
          );
      // Не агрессивная среда → всегда ok
      expect(FilterCalculator.calculate(chem(aggressive: false)).chemStatus,
          CheckStatus.ok);
      expect(
          FilterCalculator.calculate(
                  chem(aggressive: false, resistant: false))
              .chemStatus,
          CheckStatus.ok);
      // Агрессивная: «—» в справочнике = «не указано» → unknown
      expect(FilterCalculator.calculate(chem(aggressive: true)).chemStatus,
          CheckStatus.unknown);
      expect(
          FilterCalculator.calculate(chem(aggressive: true, resistant: true))
              .chemStatus,
          CheckStatus.ok);
      expect(
          FilterCalculator.calculate(chem(aggressive: true, resistant: false))
              .chemStatus,
          CheckStatus.notApplicable);
    });

    test('статусы не блокируют расчёт и не попадают в errors', () {
      final r = FilterCalculator.calculate(CalcInputs(
        shape: base.shape,
        mode: base.mode,
        height: base.height,
        dOut: base.dOut,
        dIn: base.dIn,
        beta: base.beta,
        thickness: base.thickness,
        flow: 600,
        workMode: base.workMode,
        dustNorm: base.dustNorm,
        permeability: base.permeability,
        hMax: 50,
        tMax: 80,
        gasTemperature: 120,
        aggressive: true,
        chemResistant: false,
      ));
      // C=12 (новое умолчание): ΔP₀ картриджа ≈ 30.8 < 150 → в допуске.
      expect(r.pressureStatus, CheckStatus.ok);
      expect(r.velocityStatus, CheckStatus.notApplicable);
      expect(r.hMaxStatus, CheckStatus.warning);
      expect(r.temperatureStatus, CheckStatus.notApplicable);
      expect(r.chemStatus, CheckStatus.notApplicable);
      expect(r.errors, isEmpty);
      expect(r.area, isNotNull);
    });
  });

  group('Краевые случаи', () {
    test('Q = 0 → скорость и ΔP₀ = null, масса и Q_max считаются', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 400,
        dIn: 260,
        beta: 7,
        thickness: 0.46,
        flow: 0,
        workMode: WorkMode.pulse,
        dustNorm: 1.0,
        permeability: 215,
        mediaDensity: 180,
      ));
      expect(r.filtrationSpeed, isNull);
      expect(r.pressureDropMedia, isNull);
      expect(r.pressureDropConstruction, isNull);
      expect(r.pressureDropTotal, isNull);
      expect(r.areaRequired, isNull);
      // v_доп от расхода не зависит
      expect(r.velocityAllowed, closeTo(1.0, eps));
      expect(r.flowMax, closeTo(535.299786078195, eps));
      expect(r.mediaMass, closeTo(1.78433262026065, eps));
      expect(r.pressureStatus, CheckStatus.unknown);
      expect(r.velocityStatus, CheckStatus.unknown);
      expect(r.errors, isEmpty);
    });

    test('P = 0 → ΔP₀ полотна null, конструкция считается, без ошибок', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 400,
        dIn: 260,
        beta: 7,
        flow: 600,
        permeability: 0,
      ));
      expect(r.filtrationSpeed, isNotNull);
      expect(r.pressureDropMedia, isNull);
      expect(r.pressureDropConstruction, closeTo(13.450407019120771, eps));
      expect(r.pressureDropTotal, isNull);
      expect(r.velocityAllowed, isNull);
      expect(r.pressureStatus, CheckStatus.unknown);
      expect(r.errors, isEmpty);
    });
  });

  group('Защита от ошибок', () {
    test('D_in ≥ D_out → ОШИБКА', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 260,
        dIn: 400,
        beta: 7,
      ));
      expect(r.errors, contains('ОШИБКА: D_in ≥ D_out'));
      expect(r.pleatHeight, isNull);
      expect(r.pleatCount, isNull);
    });

    test('h ≥ L → ОШИБКА', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 400,
        dIn: 260,
        beta: 7,
        capsHeight: 600,
      ));
      expect(r.errors, contains('ОШИБКА: h ≥ L'));
      expect(r.area, isNull);
    });

    test('целевая площадь недостижима → НЕДОСТИЖИМО', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byArea,
        height: 660,
        dOut: 350,
        dIn: 260,
        targetArea: 0.1,
      ));
      expect(r.errors,
          contains('НЕДОСТИЖИМО: увеличьте H или уменьшите A'));
      expect(r.pitchCalc, isNull);
    });

    test('конус: h ≥ L → ОШИБКА', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cone,
        mode: CalcMode.byBeta,
        height: 1000,
        dOutTop: 338,
        dOutBottom: 225,
        dInBottom: 135.47,
        beta: 3,
        capsHeight: 1000,
      ));
      expect(r.errors, contains('ОШИБКА: h ≥ L'));
    });

    test('складки сомкнуты у сердцевины → warning', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 400,
        dIn: 260,
        beta: 15,
        thickness: 0.6,
        gap: 2,
      ));
      expect(r.pitchInner, lessThan(r.pitchInnerMin!));
      expect(r.pleatStatus, PleatStatus.warning);
    });

    test('N = 0 (гигантский шаг) → НЕДОСТИЖИМО вместо #DIV/0! Excel', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 600,
        dOut: 100,
        dIn: 20,
        beta: 0.05,
      ));
      expect(r.errors.any((e) => e.startsWith('НЕДОСТИЖИМО')), isTrue);
      expect(r.pleatCount, isNull);
      expect(r.pitchFact, isNull);
    });

    test('нулевые размеры → ОШИБКА', () {
      final r = FilterCalculator.calculate(const CalcInputs(
        shape: FilterShape.cylinder,
        mode: CalcMode.byBeta,
        height: 0,
        dOut: 400,
        dIn: 260,
        beta: 7,
      ));
      expect(r.errors, contains('ОШИБКА: L ≤ 0'));
    });
  });
}
