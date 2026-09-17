import 'package:filter_calculator/engine/calculator.dart';
import 'package:flutter_test/flutter_test.dart';

/// #119, proof #2: вырожденный овал (aOut == bOut == D) даёт цилиндру
/// ПОБИТНО тот же результат.
///
/// Все поля CalcResult сравниваются на точное равенство, кроме:
///  - perimeterInner: относительный допуск 1e-12 + абсолютный 1e-9 мм
///    (овал — Штейнер pOut − 2πH, цилиндр — π·D_in; две float-формулы
///    одной величины, до ~2 ulp);
///  - pitchInner: относительный допуск 1e-12 + абсолютный 1e-9 мм
///    (овал считает его как W_in_min = W_факт·(ρ_min−H)/ρ_min, цилиндр —
///    как π·D_in/N; две float-формулы одной величины, до ~32 ulp на
///    глубокой сердцевине из-за сокращения разрядов в ρ_min−H);
///  - densityRefDiameter: у овала null по замыслу (опора — наружный
///    контур), у цилиндра D — сравнивается только индивидуально;
///  - curvatureRadiusMin: у цилиндра null, у вырожденного овала a
///    (радиус; minCurvatureRadius(a, a) = a·a/a даёт a побитно) —
///    сравнивается индивидуально, побитно против a.
///
/// perimeterOuter сравнивается побитно, наравне с остальными полями.
///
/// pleatStatus сравнивается ПОБИТНО, без послаблений: порог 2t+gap
/// перекидывается только в окрестности шириной в десятки ulp (мера нуль).
///
/// В рабочем коде НЕТ особого случая a == b — тест проверяет, что ветка
/// овала СЧИТАЕТ как цилиндр, а не что она вырождается в цилиндр явно.
void main() {
  test('вырожденный овал побитно равен цилиндру на сетке входов', () {
    final ds = [80.0, 289.0, 400.0, 800.0, 1500.0];
    final ratios = [0.25, 0.5, 0.75, 0.95];
    var cases = 0;
    var maxRel = 0.0;
    var maxAbs = 0.0;
    var maxRelLabel = '';

    for (final mode in CalcMode.values) {
      for (final d in ds) {
        for (final ratio in ratios) {
          final dIn = d * ratio;
          for (final cfg in _configs) {
            cases++;
            final label = '$mode D=$d dIn=$dIn ${cfg.name}';
            final rc = FilterCalculator.calculate(_cyl(mode, d, dIn, cfg));
            final ro = FilterCalculator.calculate(_oval(mode, d, dIn, cfg));
            final (rel, abs) = _compare(rc, ro, label, d);
            if (rel > maxRel) {
              maxRel = rel;
              maxAbs = abs;
              maxRelLabel = label;
            }
          }
        }
      }
    }

    expect(cases, greaterThan(100), reason: 'сетка должна быть представительной');
    // Наблюдённое максимальное расхождение pitchInner — для протокола PR.
    // ignore: avoid_print
    print('вырожденный овал vs цилиндр: случаев $cases, '
        'max относительное расхождение pitchInner = $maxRel '
        '(абс. $maxAbs мм) на «$maxRelLabel»');
  });
}

class _Cfg {
  final String name;
  final double thickness, capsHeight, kEff, gap, flow, constructionC,
      velocityCeiling, dpAllowed;
  final WorkMode workMode;
  final double? dustNorm, permeability, mediaDensity, hMax, tMax,
      gasTemperature;
  final bool? chemResistant;

  const _Cfg(
    this.name, {
    required this.thickness,
    required this.capsHeight,
    required this.kEff,
    required this.gap,
    required this.flow,
    required this.constructionC,
    required this.velocityCeiling,
    required this.dpAllowed,
    required this.workMode,
    this.dustNorm,
    this.permeability,
    this.mediaDensity,
    this.hMax,
    this.tMax,
    this.gasTemperature,
    this.chemResistant,
  });
}

const _configs = [
  _Cfg('full',
      thickness: 0.46,
      capsHeight: 26,
      kEff: 0.9,
      gap: 2.0,
      flow: 600,
      constructionC: 12,
      velocityCeiling: 1.2,
      dpAllowed: 150,
      workMode: WorkMode.pulse,
      dustNorm: 1.0,
      permeability: 215,
      mediaDensity: 180,
      hMax: 70,
      tMax: 200,
      gasTemperature: 120,
      chemResistant: true),
  _Cfg('sparse',
      thickness: 0.6,
      capsHeight: 35,
      kEff: 1.0,
      gap: 0.5,
      flow: 0,
      constructionC: 12,
      velocityCeiling: 1.2,
      dpAllowed: 150,
      workMode: WorkMode.static_,
      dustNorm: null,
      permeability: null,
      mediaDensity: null,
      hMax: null,
      tMax: null,
      gasTemperature: null,
      chemResistant: null),
];

CalcInputs _cyl(CalcMode mode, double d, double dIn, _Cfg c) => CalcInputs(
      shape: FilterShape.cylinder,
      mode: mode,
      height: 660,
      dOut: d,
      dIn: dIn,
      beta: mode == CalcMode.byBeta ? 7 : null,
      targetArea: mode == CalcMode.byArea ? 10 : null,
      pleatCount: mode == CalcMode.byN ? 120 : null,
      pleatDensity: mode == CalcMode.byDensity ? 8 : null,
      thickness: c.thickness,
      capsHeight: c.capsHeight,
      kEff: c.kEff,
      gap: c.gap,
      flow: c.flow,
      workMode: c.workMode,
      dustNorm: c.dustNorm,
      dpAllowed: c.dpAllowed,
      gasTemperature: c.gasTemperature,
      permeability: c.permeability,
      mediaDensity: c.mediaDensity,
      hMax: c.hMax,
      tMax: c.tMax,
      chemResistant: c.chemResistant,
      constructionC: c.constructionC,
      velocityCeiling: c.velocityCeiling,
    );

CalcInputs _oval(CalcMode mode, double d, double dIn, _Cfg c) => CalcInputs(
      shape: FilterShape.oval,
      mode: mode,
      height: 660,
      aOut: d,
      bOut: d,
      aIn: dIn,
      bIn: dIn,
      beta: mode == CalcMode.byBeta ? 7 : null,
      targetArea: mode == CalcMode.byArea ? 10 : null,
      pleatCount: mode == CalcMode.byN ? 120 : null,
      pleatDensity: mode == CalcMode.byDensity ? 8 : null,
      thickness: c.thickness,
      capsHeight: c.capsHeight,
      kEff: c.kEff,
      gap: c.gap,
      flow: c.flow,
      workMode: c.workMode,
      dustNorm: c.dustNorm,
      dpAllowed: c.dpAllowed,
      gasTemperature: c.gasTemperature,
      permeability: c.permeability,
      mediaDensity: c.mediaDensity,
      hMax: c.hMax,
      tMax: c.tMax,
      chemResistant: c.chemResistant,
      constructionC: c.constructionC,
      velocityCeiling: c.velocityCeiling,
    );

/// Сравнивает результат овала с цилиндром; возвращает (rel, abs)
/// расхождение pitchInner. Бросает на любом расхождении прочих полей.
/// [aOut] — наружная ось/диаметр сетки (для овала aOut, для цилиндра D_out):
/// у вырожденного овала ρ_min = a = aOut / 2.
(double, double) _compare(CalcResult rc, CalcResult ro, String label,
    double aOut) {
  void same(Object? a, Object? b, String field) =>
      expect(a, b, reason: '$label: поле $field разошлось');

  same(ro.pleatHeight, rc.pleatHeight, 'pleatHeight');
  same(ro.workingLength, rc.workingLength, 'workingLength');
  same(ro.coneSlant, rc.coneSlant, 'coneSlant');
  same(ro.dEff, rc.dEff, 'dEff');
  same(ro.pitchCalc, rc.pitchCalc, 'pitchCalc');
  same(ro.pleatCount, rc.pleatCount, 'pleatCount');
  same(ro.pleatDensityFact, rc.pleatDensityFact, 'pleatDensityFact');
  same(ro.perimeterOuter, rc.perimeterOuter, 'perimeterOuter');
  same(ro.pitchFact, rc.pitchFact, 'pitchFact');
  same(ro.betaFact, rc.betaFact, 'betaFact');
  same(ro.pleatLength, rc.pleatLength, 'pleatLength');
  same(ro.totalLength, rc.totalLength, 'totalLength');
  same(ro.area, rc.area, 'area');
  same(ro.areaDeviation, rc.areaDeviation, 'areaDeviation');
  same(ro.areaEff, rc.areaEff, 'areaEff');
  same(ro.filtrationSpeed, rc.filtrationSpeed, 'filtrationSpeed');
  same(ro.velocityAllowed, rc.velocityAllowed, 'velocityAllowed');
  same(ro.velocityByPressure, rc.velocityByPressure, 'velocityByPressure');
  same(ro.velocityByDustNorm, rc.velocityByDustNorm, 'velocityByDustNorm');
  same(ro.velocityCeiling, rc.velocityCeiling, 'velocityCeiling');
  same(ro.velocityLimit, rc.velocityLimit, 'velocityLimit');
  same(ro.pressureDropMedia, rc.pressureDropMedia, 'pressureDropMedia');
  same(ro.pressureDropConstruction, rc.pressureDropConstruction,
      'pressureDropConstruction');
  same(ro.pressureDropTotal, rc.pressureDropTotal, 'pressureDropTotal');
  same(ro.areaRequired, rc.areaRequired, 'areaRequired');
  same(ro.flowMax, rc.flowMax, 'flowMax');
  same(ro.mediaMass, rc.mediaMass, 'mediaMass');
  same(ro.pitchInnerMin, rc.pitchInnerMin, 'pitchInnerMin');
  // ПОБИТНО, без послаблений (мера нуль у границы 2t+gap).
  same(ro.pleatStatus, rc.pleatStatus, 'pleatStatus');
  same(ro.pressureStatus, rc.pressureStatus, 'pressureStatus');
  same(ro.velocityStatus, rc.velocityStatus, 'velocityStatus');
  same(ro.hMaxStatus, rc.hMaxStatus, 'hMaxStatus');
  same(ro.temperatureStatus, rc.temperatureStatus, 'temperatureStatus');
  same(ro.chemStatus, rc.chemStatus, 'chemStatus');
  same(ro.errors, rc.errors, 'errors');
  same(ro.warnings, rc.warnings, 'warnings');

  // densityRefDiameter: овал null (опора — наружный контур), цилиндр D.
  expect(ro.densityRefDiameter, isNull, reason: '$label: у овала null');
  expect(rc.densityRefDiameter, isNotNull, reason: '$label: у цилиндра D');

  // curvatureRadiusMin: у цилиндра null, у вырожденного овала a (радиус).
  // minCurvatureRadius(a, a) = a·a/a даёт a побитно — сравнение побитное.
  expect(rc.curvatureRadiusMin, isNull, reason: '$label: у цилиндра ρ_min нет');
  expect(ro.curvatureRadiusMin, aOut / 2,
      reason: '$label: у вырожденного овала ρ_min = a');

  // perimeterInner: относительный 1e-12 + абсолютный 1e-9 мм
  // (овал — Штейнер pOut − 2πH, цилиндр — π·D_in; две float-формулы одной
  // величины, до ~2 ulp — не побитно).
  final pio = ro.perimeterInner!;
  final pic = rc.perimeterInner!;
  final pAbs = (pio - pic).abs();
  final pRel = pAbs / pic.abs();
  expect(pAbs, lessThan(1e-9), reason: '$label: |ΔperimeterInner| = $pAbs мм');
  expect(pRel, lessThan(1e-12), reason: '$label: rel(perimeterInner) = $pRel');

  // pitchInner: относительный 1e-12 + абсолютный 1e-9 мм.
  final co = ro.pitchInner!;
  final cc = rc.pitchInner!;
  final abs = (co - cc).abs();
  final rel = abs / cc.abs();
  expect(abs, lessThan(1e-9), reason: '$label: |ΔpitchInner| = $abs мм');
  expect(rel, lessThan(1e-12), reason: '$label: относительное $rel');
  return (rel, abs);
}
